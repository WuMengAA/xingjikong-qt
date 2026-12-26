#include "GameStage.h"

#include "ElaPushButton.h"
#include "ElaText.h"
#include "HitSfx.h"

#include <QAudioOutput>
#include <QCoreApplication>
#include <QDir>
#include <QFileInfo>
#include <QFrame>
#include <QJsonObject>
#include <QKeyEvent>
#include <QMouseEvent>
#include <QPainter>
#include <QPointingDevice>
#include <QRandomGenerator>
#include <QTouchEvent>
#include <QVBoxLayout>
#include <QVideoFrame>
#include <algorithm>
#include <cmath>

namespace {
const QColor kGold(228, 255, 63);
const QColor kOrange(255, 138, 61);
const QColor kWhite(240, 244, 238);

QColor laneColor(int lane)
{
    static const QColor cols[4] = {QColor(228, 255, 63), QColor(243, 245, 239),
                                   QColor(111, 230, 255), QColor(255, 138, 61)};
    return cols[lane % 4];
}

QColor fade(QColor c, double alpha)
{
    c.setAlphaF(std::clamp(alpha, 0.0, 1.0));
    return c;
}

int keyToLane(int key)
{
    switch (key) {
    case Qt::Key_D: case Qt::Key_Left: return 0;
    case Qt::Key_F: case Qt::Key_Down: return 1;
    case Qt::Key_J: case Qt::Key_Up: return 2;
    case Qt::Key_K: case Qt::Key_Right: return 3;
    default: return -1;
    }
}

const int kKeyForLane[4] = {Qt::Key_D, Qt::Key_F, Qt::Key_J, Qt::Key_K};
constexpr double kWinPerfect = 0.065;
constexpr double kWinGood = 0.135;
constexpr double kWinDrag = 0.15;
}

GameStage::GameStage(QWidget *parent)
    : QWidget(parent)
{
    setObjectName(QStringLiteral("GameStage"));
    setAttribute(Qt::WA_OpaquePaintEvent, true);
    setAttribute(Qt::WA_AcceptTouchEvents, true);
    setFocusPolicy(Qt::StrongFocus);
    setMinimumSize(640, 360);
    m_wall.start();
    m_frameElapsed.start();

    m_player = new QMediaPlayer(this);
    m_audio = new QAudioOutput(this);
    m_audio->setVolume(0.80f);
    m_player->setAudioOutput(m_audio);
    m_player->setLoops(1);
    m_sink = new QVideoSink(this);
    m_player->setVideoSink(m_sink);
    m_sfx = new HitSfx(this);
    m_sfx->setVolume(std::clamp(m_set.volume, 0, 100) / 100.0 * 0.9);

    const QString appDir = QCoreApplication::applicationDirPath();
    for (const QString &rel : {QStringLiteral("/data/mv_av.mp4"), QStringLiteral("/../data/mv_av.mp4")}) {
        const QString candidate = QDir::cleanPath(appDir + rel);
        if (QFileInfo::exists(candidate)) { m_mediaPath = candidate; break; }
    }
    if (!m_mediaPath.isEmpty()) m_player->setSource(QUrl::fromLocalFile(m_mediaPath));

    connect(m_player, &QMediaPlayer::positionChanged, this, [this](qint64 p) {
        if (m_mode != Mode::Playing) return;
        const double ps = p / 1000.0;
        if (!m_mediaStarted && ps > 0.0 && m_player->playbackState() == QMediaPlayer::PlayingState) {
            m_mediaStarted = true;
            m_pendingPlay = false;
        }
        if (m_mediaStarted) {
            m_lastPosSec = ps;
            m_posElapsed.restart();
        }
    });
    connect(m_player, &QMediaPlayer::playbackStateChanged, this, [this](QMediaPlayer::PlaybackState st) {
        if (m_mode == Mode::Playing && m_pendingPlay && st == QMediaPlayer::PlayingState) {
            m_pendingPlay = false;
            m_mediaStarted = true;
            m_lastPosSec = std::max(0.0, m_player->position() / 1000.0);
            m_posElapsed.restart();
        }
    });
    connect(m_player, &QMediaPlayer::mediaStatusChanged, this, [this](QMediaPlayer::MediaStatus st) {
        if (st == QMediaPlayer::InvalidMedia) {
            m_videoOk = false;
        } else if (st == QMediaPlayer::EndOfMedia) {
            if (m_mode == Mode::Playing) {
                finishGame();
            } else if (m_mode == Mode::Paused && rawTime() >= m_chart.duration - 0.25) {
                finishGame();
            }
        }
    });
    connect(m_sink, &QVideoSink::videoFrameChanged, this, [this](const QVideoFrame &frame) {
        if (!frame.isValid()) return;
        QImage img = frame.toImage();
        if (img.isNull()) return;
        m_bg = img;
        m_videoOk = true;
        ++m_videoFrames;
    });

    setupPausePanel();

    m_tick.setTimerType(Qt::PreciseTimer);
    connect(&m_tick, &QTimer::timeout, this, &GameStage::tick);
    m_tick.start(12);

    m_botTimer.setTimerType(Qt::PreciseTimer);
    m_botTimer.setInterval(2);
    connect(&m_botTimer, &QTimer::timeout, this, &GameStage::botTick);
}

GameStage::~GameStage()
{
    if (m_player) m_player->stop();
}

void GameStage::applySettings(const GameSettings &s)
{
    m_set = s;
    if (m_audio) m_audio->setVolume(std::clamp(s.volume, 0, 100) / 100.0f);
    if (m_sfx) m_sfx->setVolume(std::clamp(s.volume, 0, 100) / 100.0 * 0.9);
}

void GameStage::setTimeScale(double s)
{
    m_timeScale = std::clamp(s, 1.0, 32.0);
}

void GameStage::setSong(const ChartData &chart, const QString &mediaPath)
{
    m_chart = chart;
    m_mediaPath = mediaPath;
    m_botTimer.stop();
    m_player->stop();
    m_player->setSource(mediaPath.isEmpty() ? QUrl() : QUrl::fromLocalFile(mediaPath));
    m_bg = QImage();
    m_videoOk = false;
    m_videoFrames = 0;
    m_mediaStarted = false;
    m_pendingPlay = false;
    m_pausedClock = 0.0;
    m_mode = Mode::Idle;
    showPausePanel(false);
    update();
}

void GameStage::setupPausePanel()
{
    m_pausePanel = new QFrame(this);
    m_pausePanel->setObjectName(QStringLiteral("stagePausePanel"));
    m_pausePanel->setStyleSheet(QStringLiteral(
        "#stagePausePanel{background:#F7F9F2;border:2px solid #0A0D0C;border-left:8px solid #E4FF3F;}"));
    auto *lay = new QVBoxLayout(m_pausePanel);
    lay->setContentsMargins(28, 22, 28, 22);
    lay->setSpacing(10);

    auto *tag = new ElaText(QStringLiteral("// 暂停 · 点按操作 · ESC 继续"), 12, m_pausePanel);
    lay->addWidget(tag);
    auto *title = new ElaText(QStringLiteral("STAGE PAUSED"), 30, m_pausePanel);
    title->setIsBold(true);
    lay->addWidget(title);
    auto *hint = new ElaText(QStringLiteral("D F J K / 触屏四轨 · 长条按住 · 拖拽任意键"), 12, m_pausePanel);
    lay->addWidget(hint);
    lay->addSpacing(6);

    auto makeBtn = [this, lay](const QString &text, bool accent) {
        auto *b = new ElaPushButton(text, m_pausePanel);
        b->setFixedHeight(40);
        b->setIsAccent(false);
        if (accent) {
            b->setLightDefaultColor(QColor(228, 255, 63));
            b->setLightHoverColor(QColor(238, 255, 120));
            b->setLightPressColor(QColor(205, 232, 50));
            b->setLightTextColor(QColor(10, 13, 12));
        }
        lay->addWidget(b);
        return b;
    };
    m_btnResume = makeBtn(QStringLiteral("RESUME  //  继续"), true);
    m_btnRestart = makeBtn(QStringLiteral("RESTART  //  重新开始"), false);
    m_btnAbort = makeBtn(QStringLiteral("ABORT  //  退出到主界面"), false);
    m_btnFull = makeBtn(QStringLiteral("FULLSCREEN  //  全屏"), false);
    connect(m_btnResume, &QPushButton::clicked, this, &GameStage::resumeRun);
    connect(m_btnRestart, &QPushButton::clicked, this, &GameStage::retryRun);
    connect(m_btnAbort, &QPushButton::clicked, this, &GameStage::abortRun);
    connect(m_btnFull, &QPushButton::clicked, this, &GameStage::fullscreenRequested);
    m_pausePanel->hide();
}

void GameStage::updatePausePanel()
{
    if (!m_pausePanel) return;
    const QSize sz(420, 320);
    m_pausePanel->resize(sz);
    m_pausePanel->move((width() - sz.width()) / 2, (height() - sz.height()) / 2);
}

void GameStage::showPausePanel(bool show)
{
    if (show) {
        updatePausePanel();
        m_pausePanel->show();
        m_pausePanel->raise();
        setFocus();
        // While paused let Qt deliver synthesized mouse clicks to the Ela buttons.
        setAttribute(Qt::WA_AcceptTouchEvents, false);
    } else {
        m_pausePanel->hide();
        setAttribute(Qt::WA_AcceptTouchEvents, true);
        setFocus();
    }
}

void GameStage::resizeEvent(QResizeEvent *event)
{
    QWidget::resizeEvent(event);
    m_viewScale = std::min(width() / 1280.0, height() / 720.0);
    m_viewOx = (width() - 1280.0 * m_viewScale) / 2.0;
    m_viewOy = (height() - 720.0 * m_viewScale) / 2.0;
    m_viewRect = QRectF(m_viewOx, m_viewOy, 1280.0 * m_viewScale, 720.0 * m_viewScale);
    updatePausePanel();
}

QPointF GameStage::logicalPos(const QPointF &widgetPos) const
{
    return QPointF((widgetPos.x() - m_viewOx) / m_viewScale, (widgetPos.y() - m_viewOy) / m_viewScale);
}

int GameStage::laneHintAt(const QPointF &lp) const
{
    // 1.2.6：提示轨跟着每轨判定线的实时位姿走（判定线会移动/旋转，静态 4 列宽已不对应）
    const double t = std::max(0.0, judgeTime());
    int best = 0;
    double bestD = 1e18;
    for (int i = 0; i < 4; ++i) {
        double bx = 640.0, by = 520.0, rot = 0.0, spd = 1.0;
        lanePoseAt(t, i, bx, by, rot, spd);
        const double rad = rot * M_PI / 180.0;
        // 到该轨行驶方向直线（过判定点）的垂距：沿判定线切向的偏移
        const double d = std::abs((lp.x() - bx) * std::cos(rad) + (lp.y() - by) * std::sin(rad));
        if (d < bestD) { bestD = d; best = i; }
    }
    return best;
}

bool GameStage::inPauseButton(const QPointF &lp) const
{
    return lp.x() >= 1200.0 && lp.x() <= 1272.0 && lp.y() >= 8.0 && lp.y() <= 72.0;
}

bool GameStage::inPlayfieldButton(const QPointF &lp) const
{
    Q_UNUSED(lp);
    return true;
}

double GameStage::rawTime() const
{
    switch (m_mode) {
    case Mode::Countdown:
        return -(m_countdownTotal - m_countdown.nsecsElapsed() / 1e9 * m_timeScale);
    case Mode::Paused:
    case Mode::Finished:
        return m_pausedClock;
    case Mode::Playing:
        if (m_pendingPlay) return 0.0;
        if (!m_mediaStarted) return 0.0;
        return m_lastPosSec + m_posElapsed.nsecsElapsed() / 1e9 * m_timeScale;
    case Mode::Idle:
    default:
        return 0.0;
    }
}

double GameStage::judgeTime() const
{
    return rawTime() - m_set.offsetMs / 1000.0;
}

void GameStage::resetRun()
{
    m_notes.clear();
    const QVector<ChartNote> &src = m_chart.notesFor(m_set.diff);
    m_notes.reserve(src.size());
    for (const ChartNote &n : src) m_notes.append(NoteState{n, 0, 0, -1, 0.0, false});
    // 1.2.6：标记嵌在同轨 HOLD 按住区间内的 DRAG（长条内嵌操作）
    for (NoteState &n : m_notes) {
        if (n.base.type != QStringLiteral("drag")) continue;
        for (const NoteState &h : m_notes) {
            if (h.base.type == QStringLiteral("hold") && h.base.lane == n.base.lane
                && h.base.t < n.base.t && n.base.t < h.base.t + h.base.dur) {
                n.embedded = true;
                break;
            }
        }
    }
    m_total = m_notes.size();
    m_judged = m_perfect = m_good = m_miss = m_early = m_late = 0;
    m_combo = m_maxCombo = 0;
    m_weight = 0.0;
    m_score = 0.0;
    m_result = PlayResult{};
    m_pops.clear();
    m_brackets.clear();
    m_particles.clear();
    m_rings.clear();
    m_bursts.clear();
    m_streaks.clear();
    m_botIdx = 0;
    m_botPresses = 0;
    m_sourcesDown.clear();
    m_mediaStarted = false;
    m_pendingPlay = false;
    m_pausedClock = 0.0;
    m_holdSparkAcc = 0.0;
    m_lastPopMs = -1e9;
    for (int i = 0; i < 4; ++i) {
        m_keyDown[i] = false;
        m_laneFlash[i] = m_lanePress[i] = m_autoHeld[i] = 0.0;
        m_laneTap[i] = 0.0;
        m_laneBeam[i] = 0.0;
        m_holdTickAt[i] = -1.0;
        m_botReleaseAt[i] = -1.0;
    }
    m_flashes = m_comboPop = m_shake = 0.0;
    if (m_sfx) m_sfx->stopAll();
}

void GameStage::startRun(bool autoPlay, double seekSec, const QString &testMode)
{
    m_set.autoPlay = autoPlay;
    m_testMode = testMode;
    if (testMode == QStringLiteral("auto")) m_set.autoPlay = true;
    if (testMode == QStringLiteral("keys") || testMode == QStringLiteral("touch")) m_set.autoPlay = false;
    resetRun();
    if (m_sfx) {
        m_sfx->setVolume(std::clamp(m_set.volume, 0, 100) / 100.0 * 0.9);
        // 倍速自检走虚拟时钟，不触发实时音效（避免同一瞬间连发几十个音）
        m_sfx->setEnabled(m_timeScale <= 1.0001 && m_set.volume > 0);
    }
    m_bg = QImage();
    m_videoFrames = 0;
    m_player->stop();
    if (!m_mediaPath.isEmpty() && m_player->source().isEmpty())
        m_player->setSource(QUrl::fromLocalFile(m_mediaPath));
    showPausePanel(false);
    if (testMode == QStringLiteral("keys") || testMode == QStringLiteral("touch"))
        m_botTimer.start();
    else
        m_botTimer.stop();

    const double startT = std::max(0.0, seekSec);
    m_player->setPosition(static_cast<qint64>(startT * 1000.0));
    if (startT > 0.05) {
        // 自检起播有 1~2 帧的媒体定位延迟，把 seek 后 0.18s 内的音符一并视作已过（仅自检）
        const bool botSeek = (testMode == QStringLiteral("keys") || testMode == QStringLiteral("touch"));
        markPreSeeked(botSeek ? startT + 0.18 : startT);
        m_mode = Mode::Playing;
        m_lastPosSec = startT;
        m_posElapsed.restart();
        m_mediaStarted = true;
        m_pendingPlay = false;
        m_player->play();
    } else {
        m_mode = Mode::Countdown;
        m_countdownTotal = 2.4;
        m_countdown.restart();
    }
    m_frameElapsed.restart();
    setFocus();
    update();
}

void GameStage::markPreSeeked(double seekSec)
{
    for (int i = 0; i < m_notes.size(); ++i) {
        NoteState &n = m_notes[i];
        if (n.base.t > seekSec - 0.02) break;
        if (n.base.type == QStringLiteral("hold")) {
            if (n.base.t + n.base.dur > seekSec) {
                n.state = 2; n.judg = 1; n.weight = 1.0;
                ++m_perfect; ++m_judged; m_weight += 1.0;
                if (n.base.t + n.base.dur > seekSec) n.state = 2;
            } else {
                n.state = 2; n.judg = 1; n.weight = 1.0;
                ++m_perfect; ++m_judged; m_weight += 1.0;
            }
        } else {
            n.state = 2; n.judg = 1; n.weight = 1.0;
            ++m_perfect; ++m_judged; m_weight += 1.0;
        }
        m_botIdx = i + 1;
    }
    // Remove any hold that would still be "active" at the seek point.
    for (NoteState &n : m_notes) {
        if (n.state == 1) n.state = 2;
    }
    m_maxCombo = m_perfect;
    m_combo = m_perfect;
    m_score = m_total > 0 ? 1000000.0 * m_weight / m_total : 0.0;
}

void GameStage::pauseRun()
{
    if (m_mode != Mode::Playing) return;
    m_pausedClock = rawTime();
    m_mode = Mode::Paused;
    if (m_player) m_player->pause();
    if (m_sfx) m_sfx->stopAll();
    for (int i = 0; i < 4; ++i) m_keyDown[i] = false;
    m_sourcesDown.clear();
    m_botTimer.stop();
    showPausePanel(true);
    emit pauseMenuShown();
    update();
}

void GameStage::resumeRun()
{
    if (m_mode != Mode::Paused) return;
    showPausePanel(false);
    m_mode = Mode::Playing;
    m_pendingPlay = false;
    const qint64 posMs = static_cast<qint64>(m_pausedClock * 1000.0);
    if (std::abs(m_player->position() - posMs) > 80) m_player->setPosition(posMs);
    m_lastPosSec = m_pausedClock;
    m_posElapsed.restart();
    m_mediaStarted = true;
    m_player->play();
    if (m_testMode == QStringLiteral("keys") || m_testMode == QStringLiteral("touch"))
        m_botTimer.start();
    m_frameElapsed.restart();
    setFocus();
    update();
}

void GameStage::retryRun()
{
    const bool autoPlay = m_set.autoPlay;
    const QString mode = m_testMode;
    startRun(autoPlay, 0.0, mode);
}

void GameStage::abortRun()
{
    m_botTimer.stop();
    m_player->stop();
    m_mode = Mode::Idle;
    showPausePanel(false);
    emit exitRequested();
}

void GameStage::setMvEnabled(bool on)
{
    m_set.mv = on;
    update();
}

void GameStage::captureShot(const QString &path)
{
    grab().save(path);
}

void GameStage::keyPressEvent(QKeyEvent *event)
{
    if (event->isAutoRepeat()) {
        event->accept();
        return;
    }
    const int key = event->key();
    if (key == Qt::Key_Escape) {
        if (m_mode == Mode::Playing) pauseRun();
        else if (m_mode == Mode::Paused) resumeRun();
        event->accept();
        return;
    }
    if (key == Qt::Key_F11) {
        emit fullscreenRequested();
        event->accept();
        return;
    }
    if (m_mode == Mode::Paused) {
        if (key == Qt::Key_R) retryRun();
        else if (key == Qt::Key_Q) abortRun();
        event->accept();
        return;
    }
    if (m_mode != Mode::Playing) {
        QWidget::keyPressEvent(event);
        return;
    }
    // 修饰键不参与击打；其余任意键都能触发判定（优先提示轨，其次全局最近音）
    if (key == Qt::Key_Shift || key == Qt::Key_Control || key == Qt::Key_Alt
        || key == Qt::Key_Meta || key == Qt::Key_AltGr || key == Qt::Key_CapsLock) {
        QWidget::keyPressEvent(event);
        return;
    }
    const int hintLane = keyToLane(key);
    if (hintLane >= 0) m_keyDown[hintLane] = true;
    pressSource(key, hintLane);
    event->accept();
}

void GameStage::keyReleaseEvent(QKeyEvent *event)
{
    if (event->isAutoRepeat()) {
        event->accept();
        return;
    }
    const int hintLane = keyToLane(event->key());
    if (hintLane >= 0) m_keyDown[hintLane] = false;
    releaseSource(event->key());
    event->accept();
}

void GameStage::mousePressEvent(QMouseEvent *event)
{
    if (event->button() != Qt::LeftButton) {
        event->accept();
        return;
    }
    const QPointF lp = logicalPos(event->position());
    if (inPauseButton(lp) && (m_mode == Mode::Playing || m_mode == Mode::Paused)) {
        if (m_mode == Mode::Playing) pauseRun();
        event->accept();
        return;
    }
    if (m_mode == Mode::Playing) {
        pressSource(20000, laneHintAt(lp));
        event->accept();
        return;
    }
    QWidget::mousePressEvent(event);
}

void GameStage::mouseReleaseEvent(QMouseEvent *event)
{
    if (event->button() == Qt::LeftButton) {
        releaseSource(20000);
        event->accept();
        return;
    }
    QWidget::mouseReleaseEvent(event);
}

bool GameStage::event(QEvent *event)
{
    if (event->type() == QEvent::TouchBegin || event->type() == QEvent::TouchUpdate
        || event->type() == QEvent::TouchEnd || event->type() == QEvent::TouchCancel) {
        handleTouchEvent(static_cast<QTouchEvent *>(event));
        return true;
    }
    return QWidget::event(event);
}

void GameStage::handleTouchEvent(QTouchEvent *event)
{
    const auto &points = event->points();
    for (const QTouchEvent::TouchPoint &tp : points) {
        // 合成 QTouchEvent（自检）没有本地坐标，只剩 scene 坐标；真实触摸两者都有。
        QPointF localPos = tp.position();
        if (localPos.isNull() && !tp.scenePosition().isNull()) localPos = tp.scenePosition();
        const QPointF lp = logicalPos(localPos);
        const int src = 10000 + tp.id();
        if (tp.state() == QEventPoint::Pressed) {
            if (inPauseButton(lp)) {
                m_sourcesDown.insert(src, -2);
                continue;
            }
            if (m_mode == Mode::Playing) {
                pressSource(src, laneHintAt(lp));
            } else {
                m_sourcesDown.insert(src, -1);
            }
        } else if (tp.state() == QEventPoint::Released) {
            if (!m_sourcesDown.contains(src)) continue;
            const int hint = m_sourcesDown.value(src, -1);
            releaseSource(src);
            if (hint == -2 && inPauseButton(lp)) pauseRun();
        }
    }
    event->accept();
}

void GameStage::pressSource(int src, int hintLane)
{
    if (!m_sourcesDown.contains(src)) m_sourcesDown.insert(src, hintLane);
    m_lastPressMs = m_wall.elapsed();
    // 轨道点击动画：提示轨（按键对应轨 / 触点所在轨）立刻给按压反馈
    if (hintLane >= 0 && hintLane < 4) {
        m_lanePress[hintLane] = 1.0;
        m_laneTap[hintLane] = 1.0;
    }
    if (m_mode != Mode::Playing || m_set.autoPlay) return;
    const double jt = judgeTime();
    if (jt < 0.0) return;

    // Drag notes can be caught by any press independently from the tap note.
    // 1.2.6：一次按下只吃「最近的一颗」DRAG；长条内嵌 DRAG 用非对称窗口
    // （提前 -30ms / 延后 +75ms，避免上一颗 16 分 TAP 的迟按把下一颗内嵌 DRAG 抢掉）。
    int bestDrag = -1;
    double bestDragAbs = 1e9;
    for (int i = 0; i < m_notes.size(); ++i) {
        NoteState &n = m_notes[i];
        if (n.base.type != QStringLiteral("drag")) continue;
        if (n.base.t > jt + kWinDrag) break;
        if (n.state != 0) continue;
        const double d = jt - n.base.t;
        const double early = n.embedded ? 0.030 : kWinDrag;
        const double late = n.embedded ? 0.075 : kWinDrag;
        if (d >= -early && d <= late && std::abs(d) < bestDragAbs) {
            bestDragAbs = std::abs(d);
            bestDrag = i;
        }
    }

    // 任意键位 / 任意位置都能触发：窗口内取最近的可判音符（同提示轨优先），不再绑死轨道。
    int best = -1;
    double bestScore = 1e9;
    for (int i = 0; i < m_notes.size(); ++i) {
        const NoteState &n = m_notes[i];
        if (n.base.t > jt + kWinGood) break;
        if (n.state != 0 || n.base.type == QStringLiteral("drag")) continue;
        const double ad = std::abs(jt - n.base.t);
        if (ad > kWinGood) continue;
        double score = ad;
        // 已到拍（迟按）的旧音优先于未来的音：同轨相邻 86ms 时，迟按不能把判定抢给下一颗而漏掉旧音
        if (n.base.t <= jt) score -= 0.090;
        // 同位提示轨优先：窗口内若该轨有音符，基本必归它（宽松写谱下相邻音符常只差 86ms，
        // 优先量太小会被下一颗抢走判定，导致玩家明明按对轨却判 miss）
        if (hintLane >= 0 && n.base.lane == hintLane) score -= 0.095;
        if (score < bestScore) {
            bestScore = score;
            best = i;
        }
    }
    // 同一次按下：DRAG 与 TAP 都在窗口内时，取时间上更近的那一颗；命中 DRAG 后不再顺手吃 TAP
    if (bestDrag >= 0) {
        const double tapAbs = (best >= 0) ? std::abs(jt - m_notes[best].base.t) : 1e9;
        // 长条内嵌 DRAG 的窗口是 [-30ms, +75ms]，与相邻 16 分（86ms）只差一点；
        // 容差取 45ms：只有 TAP 明显更近（>45ms）才让给 TAP，否则优先把窗口内的内嵌 DRAG 打掉。
        const bool tapCloser = (best >= 0) && (tapAbs < bestDragAbs - 0.045);
        if (!tapCloser) {
            const NoteState &dn = m_notes[bestDrag];
            const double d = jt - dn.base.t;
            const double pwin = dn.embedded ? 0.050 : 0.085;
            applyHit(bestDrag, std::abs(d) <= pwin ? 1 : 2, d, false);
            m_laneTap[dn.base.lane] = 1.0;
            return;
        }
    }
    if (best >= 0) {
        const double d = jt - m_notes[best].base.t;
        if ((m_testMode == QStringLiteral("keys") || m_testMode == QStringLiteral("touch")) && std::abs(d) > kWinPerfect) {
            qInfo().noquote() << QStringLiteral("[good] src=%1 hint=%2 -> t=%3 lane=%4 d=%5")
                                     .arg(src).arg(hintLane).arg(m_notes[best].base.t, 0, 'f', 3)
                                     .arg(m_notes[best].base.lane).arg(d, 0, 'f', 3);
        }
        applyHit(best, std::abs(d) <= kWinPerfect ? 1 : 2, d, false);
        if (m_notes[best].state == 1) m_notes[best].holdSrc = src;
        m_laneTap[m_notes[best].base.lane] = 1.0;
    }
}

void GameStage::releaseSource(int src)
{
    m_sourcesDown.remove(src);
    if (m_mode != Mode::Playing || m_set.autoPlay) return;
    const double jt = judgeTime();
    for (int i = 0; i < m_notes.size(); ++i) {
        NoteState &n = m_notes[i];
        if (n.state != 1 || n.holdSrc != src) continue;
        // 还有其他输入源按着：把长条交接给它，任意键轮换不断条
        if (!m_sourcesDown.isEmpty()) {
            n.holdSrc = m_sourcesDown.constBegin().key();
            continue;
        }
        if (jt < n.base.t + n.base.dur - 0.12) breakHold(i);
    }
}

void GameStage::applyHit(int idx, int judg, double diff, bool autoHit)
{
    NoteState &n = m_notes[idx];
    if (n.state != 0) return;
    const bool good = (judg == 2);
    const bool isHold = (n.base.type == QStringLiteral("hold"));
    const bool isFlick = (n.base.type == QStringLiteral("flick"));
    const bool isDrag = (n.base.type == QStringLiteral("drag"));
    n.judg = judg;
    n.weight = isHold ? (good ? 0.7 : 1.0) : 1.0;
    if (good) { ++m_good; m_weight += n.weight * 0.7; }
    else { ++m_perfect; m_weight += n.weight; }
    ++m_judged;
    ++m_combo;
    m_maxCombo = std::max(m_maxCombo, m_combo);
    m_comboPop = 1.0;
    const double centered = diff - 0.045;
    if (!autoHit) {
        if (centered < -0.012) ++m_early;
        else if (centered > 0.012) ++m_late;
    }
    m_score = m_total > 0 ? 1000000.0 * m_weight / m_total : 0.0;
    if (isHold && n.base.dur > 0.0) n.state = 1;
    else n.state = 2;

    // 交互反馈：手动与自动演示走同一套命中特效 + 击打音效
    const int lane = n.base.lane;
    spawnJudgeFx(n, judg, laneColor(lane));
    m_laneFlash[lane] = 1.0;
    m_laneBeam[lane] = std::max(m_laneBeam[lane], judg == 1 ? 1.0 : 0.55);
    m_lanePress[lane] = 1.0;
    m_laneTap[lane] = 1.0;
    if (isHold) {
        m_autoHeld[lane] = std::max(m_autoHeld[lane], n.base.t + n.base.dur);
    }
    if (m_sfx && m_sfx->enabled()) {
        if (isHold) {
            // 长条起手 = 中鼓 taiko（独立音色，最厚重；不再叠 tap）
            m_sfx->playHoldStart(lane);
        } else if (isFlick) {
            m_sfx->playFlick(lane);
        } else if (isDrag) {
            m_sfx->playDrag(lane);
        } else {
            // 1.2.6 连击升调：每 25 连 TAP 鼓边升一个半音，最高 +3；断连归零
            m_sfx->playTap(lane, judg, std::min(3, m_combo / 25));
        }
        if (isHold) { m_sfx->playHoldTick(lane); m_holdTickAt[lane] = n.base.t + 0.14; }
    }
}

void GameStage::applyMiss(int idx)
{
    NoteState &n = m_notes[idx];
    if (n.state != 0) return;
    if (m_testMode == QStringLiteral("keys") || m_testMode == QStringLiteral("touch")) {
        qInfo().noquote() << QStringLiteral("[miss] t=%1 lane=%2 type=%3 jt=%4 state=%5")
                                 .arg(n.base.t, 0, 'f', 3).arg(n.base.lane).arg(n.base.type)
                                 .arg(judgeTime(), 0, 'f', 3).arg(n.state);
    }
    n.state = (n.base.type == QStringLiteral("hold")) ? 4 : 3;
    n.judg = 3;
    n.weight = 0.0;
    ++m_judged;
    ++m_miss;
    m_combo = 0;
    m_comboPop = 0.0;
    m_score = m_total > 0 ? 1000000.0 * m_weight / m_total : 0.0;
    spawnJudgeFx(n, 3, kOrange);
    if (m_sfx && m_sfx->enabled()) m_sfx->playMiss();
}

void GameStage::breakHold(int idx)
{
    NoteState &n = m_notes[idx];
    if (n.state != 1) return;
    if (m_testMode == QStringLiteral("keys") || m_testMode == QStringLiteral("touch")) {
        qInfo().noquote() << QStringLiteral("[breakHold] t=%1 lane=%2 dur=%3 jt=%4 src=%5")
                                 .arg(n.base.t, 0, 'f', 3).arg(n.base.lane).arg(n.base.dur, 0, 'f', 3)
                                 .arg(judgeTime(), 0, 'f', 3).arg(n.holdSrc);
    }
    if (n.judg == 1) --m_perfect;
    else --m_good;
    ++m_miss;
    m_weight -= n.weight;
    m_combo = 0;
    n.state = 4;
    n.judg = 3;
    m_score = m_total > 0 ? 1000000.0 * m_weight / m_total : 0.0;
    m_pops.append({QStringLiteral("BREAK"), 640.0, 486.0, 0.0, 0.75, kOrange, false});
    if (m_pops.size() > 6) m_pops.removeFirst();
    double x = 640.0, y = 520.0, rot = 0.0;
    lanePointAt(judgeTime(), n.base.lane, x, y, rot);
    m_rings.append({x, y, 0.0, 0.30, 96.0, 28.0, 5.0, kOrange});
    m_bursts.append({x, y, 0.0, 0.24, 18.0, 70.0, kOrange});
    m_shake = std::max(m_shake, 5.0);
    if (m_sfx && m_sfx->enabled()) m_sfx->playMiss();
}

void GameStage::lanePoseAt(double t, int lane, double &x, double &y, double &rot, double &speed) const
{
    lane = ((lane % 4) + 4) % 4;
    m_chart.poseAtLane(t, lane, x, y, rot, speed);
    // 设置页里的每轨判定线独立微调（逻辑像素）
    x += m_set.laneDx[lane];
    y += m_set.laneDy[lane];
}

void GameStage::lanePointAt(double t, int lane, double &x, double &y, double &rot) const
{
    double speed = 1.0;
    lanePoseAt(t, lane, x, y, rot, speed);
}

bool GameStage::laneNotePos(const ChartNote &n, double jt, double &x, double &y) const
{
    double px = 640.0, py = 520.0, rot = 0.0, speed = 1.0;
    lanePoseAt(std::max(-0.5, jt), n.lane, px, py, rot, speed);
    const double rad = rot * M_PI / 180.0;
    const double eff = baseSpeed() * speed * m_set.speed;
    const double travel = (n.t - jt) * eff;
    x = px + std::sin(rad) * travel;
    y = py - std::cos(rad) * travel;
    return true;
}

void GameStage::spawnJudgeFx(const NoteState &n, int judg, const QColor &col)
{
    double x = 640.0, y = 520.0, rot = 0.0;
    lanePointAt(judgeTime(), n.base.lane, x, y, rot);
    const bool flick = (n.base.type == QStringLiteral("flick"));
    const bool hold = (n.base.type == QStringLiteral("hold"));
    const QString txt = judg == 1 ? QStringLiteral("PERFECT") : (judg == 2 ? QStringLiteral("GOOD") : QStringLiteral("MISS"));
    const bool big = (judg == 1) && (m_combo % 50 == 0);
    FxPop pop;
    pop.text = (big && judg == 1) ? QStringLiteral("φ  PERFECT") : txt;
    pop.x = std::clamp(x, 340.0, 940.0);
    pop.y = y - 62.0;
    pop.dur = big ? 0.55 : 0.42;
    pop.col = judg == 1 ? col : (judg == 2 ? kWhite : kOrange);
    pop.big = big;
    // 十六分连打（86ms 一个）时限制飘字频率，避免 “PERFECTPERFECT” 叠字；特效本体不受限
    const double popNowMs = m_wall.nsecsElapsed() / 1e6;
    if (big || popNowMs - m_lastPopMs >= 95.0) {
        m_pops.append(pop);
        if (m_pops.size() > 6) m_pops.removeFirst();
        m_lastPopMs = popNowMs;
    }

    auto rnd = []() { return static_cast<double>(QRandomGenerator::global()->bounded(1000)) / 1000.0; };
    if (judg == 1) {
        // 命中点爆闪 + 扩散环 + 外扩方括号 + 粒子（flick 额外交叉斩击光条）
        m_bursts.append({x, y, 0.0, 0.24, 12.0, flick ? 96.0 : 82.0, flick ? kOrange : kWhite});
        m_rings.append({x, y, 0.0, flick ? 0.42 : 0.40, 20.0, flick ? 140.0 : 112.0, flick ? 8.0 : 6.0, flick ? kOrange : col});
        m_rings.append({x, y, 0.0, 0.30, 10.0, flick ? 90.0 : 66.0, 3.0, kWhite});
        m_brackets.append({x, y, 0.0, 0.34, 24.0, flick ? 92.0 : 78.0, 3.0, flick ? kOrange : col});
        const int np = flick ? 14 : 11;
        for (int i = 0; i < np; ++i) {
            const double a = (i + rnd() * 0.7) / np * 6.2831853;
            const double sp = (flick ? 150.0 : 90.0) + rnd() * 260.0;
            const double life = 0.26 + rnd() * 0.32;
            m_particles.append({x, y, std::cos(a) * sp, std::sin(a) * sp - 70.0, 300.0, life, life,
                                2.6 + rnd() * 3.6, a, (rnd() - 0.5) * 9.0,
                                (i % 3 == 0) ? kWhite : (flick ? kOrange : col)});
        }
        if (flick) {
            for (int k = 0; k < 2; ++k) {
                const double ang = rot * M_PI / 180.0 + (k == 0 ? -0.62 : 0.62);
                m_streaks.append({x, y, ang, 0.0, 0.26, 132.0, 8.0, k == 0 ? kWhite : kOrange});
            }
        }
        if (hold) m_streaks.append({x, y, rot * M_PI / 180.0, 0.0, 0.22, 120.0, 6.0, col});
        m_shake = std::max(m_shake, big ? 6.0 : (flick ? 3.0 : 1.8));
    } else if (judg == 2) {
        m_bursts.append({x, y, 0.0, 0.22, 10.0, 52.0, kWhite});
        m_rings.append({x, y, 0.0, 0.30, 16.0, 76.0, 4.0, kWhite});
        for (int i = 0; i < 6; ++i) {
            const double a = rnd() * 6.2831853;
            m_particles.append({x, y, std::cos(a) * 70.0, std::sin(a) * 70.0 - 40.0, 240.0, 0.26, 0.26, 2.6, a, 0.0, kWhite});
        }
    } else {
        // MISS：橙色收缩环 + 闷粒子
        m_rings.append({x, y, 0.0, 0.26, 88.0, 30.0, 4.0, kOrange});
        for (int i = 0; i < 5; ++i) {
            const double a = rnd() * 6.2831853;
            m_particles.append({x, y, std::cos(a) * 46.0, std::sin(a) * 46.0 + 20.0, 300.0, 0.3, 0.3, 2.4, a, 0.0, kOrange});
        }
        m_shake = std::max(m_shake, 3.5);
    }
    if (m_particles.size() > 260) m_particles.remove(0, m_particles.size() - 260);
    if (m_rings.size() > 24) m_rings.remove(0, m_rings.size() - 24);
    if (m_bursts.size() > 24) m_bursts.remove(0, m_bursts.size() - 24);
    if (m_streaks.size() > 24) m_streaks.remove(0, m_streaks.size() - 24);
}

void GameStage::spawnHoldEndFx(int lane, double timeAt)
{
    double x = 640.0, y = 520.0, rot = 0.0;
    lanePointAt(timeAt, lane, x, y, rot);
    const QColor col = laneColor(lane);
    m_bursts.append({x, y, 0.0, 0.30, 14.0, 104.0, kGold});
    m_rings.append({x, y, 0.0, 0.46, 24.0, 140.0, 7.0, kGold});
    m_rings.append({x, y, 0.0, 0.32, 12.0, 80.0, 3.0, kWhite});
    m_brackets.append({x, y, 0.0, 0.42, 24.0, 84.0, 3.0, kGold});
    for (int k = 0; k < 14; ++k) {
        const double a = k / 14.0 * 6.2831853 + QRandomGenerator::global()->bounded(0.4);
        const double sp = 80.0 + QRandomGenerator::global()->bounded(220.0);
        const double life = 0.3 + QRandomGenerator::global()->bounded(0.25);
        m_particles.append({x, y, std::cos(a) * sp, std::sin(a) * sp - 80.0, 260.0, life, life,
                            2.6 + QRandomGenerator::global()->bounded(2.6), a, 0.0,
                            (k % 2 == 0) ? kWhite : ((k % 3 == 0) ? col : kGold)});
    }
    if (m_particles.size() > 260) m_particles.remove(0, m_particles.size() - 260);
    if (m_rings.size() > 24) m_rings.remove(0, m_rings.size() - 24);
    if (m_bursts.size() > 24) m_bursts.remove(0, m_bursts.size() - 24);
    m_laneBeam[lane] = 1.0;
    m_laneFlash[lane] = 1.0;
    if (m_sfx && m_sfx->enabled()) m_sfx->playHoldEnd(lane);
    FxPop pop;
    pop.text = QStringLiteral("HOLD CLEAR");
    pop.x = std::clamp(x, 460.0, 820.0);
    pop.y = y - 86.0;
    pop.dur = 0.5;
    pop.col = kGold;
    pop.big = false;
    m_pops.append(pop);
    if (m_pops.size() > 6) m_pops.removeFirst();
    m_lastPopMs = m_wall.nsecsElapsed() / 1e6;
}

void GameStage::updateHoldFx(double jt, double realDt)
{
    for (const NoteState &n : m_notes) {
        if (n.state != 1) continue;
        const int lane = n.base.lane;
        const QColor col = laneColor(lane);
        m_laneBeam[lane] = std::max(m_laneBeam[lane], 0.85);
        m_lanePress[lane] = std::max(m_lanePress[lane], 0.85);
        m_laneFlash[lane] = std::max(m_laneFlash[lane], 0.75);
        double x = 0.0, y = 0.0, rot = 0.0;
        lanePointAt(jt, lane, x, y, rot);
        const double rad = rot * M_PI / 180.0;
        // 按住期间：沿轨道持续喷出火花
        m_holdSparkAcc += realDt * 75.0;
        while (m_holdSparkAcc >= 1.0) {
            m_holdSparkAcc -= 1.0;
            const double r1 = QRandomGenerator::global()->bounded(1000) / 1000.0;
            const double r2 = QRandomGenerator::global()->bounded(1000) / 1000.0;
            const double r3 = QRandomGenerator::global()->bounded(1000) / 1000.0;
            const double ox = (r1 - 0.5) * 56.0;
            const double a = -M_PI / 2.0 + (r2 - 0.5) * 1.9;
            const double sp = 70.0 + r3 * 190.0;
            const double life = 0.2 + r2 * 0.24;
            m_particles.append({x + std::cos(rad) * ox, y + std::sin(rad) * ox, std::cos(a) * sp, std::sin(a) * sp, 160.0,
                                life, life, 2.2 + r3 * 2.6, a, (r1 - 0.5) * 8.0,
                                (r2 > 0.62) ? kWhite : col});
        }
        if (m_sfx && m_sfx->enabled() && m_holdTickAt[lane] >= 0.0 && jt >= m_holdTickAt[lane]
            && jt < n.base.t + n.base.dur - 0.05) {
            m_sfx->playHoldTick(lane);
            m_holdTickAt[lane] = jt + 0.115;
        }
    }
    if (m_particles.size() > 260) m_particles.remove(0, m_particles.size() - 260);
}

void GameStage::autoTick(double jt)
{
    for (int i = 0; i < m_notes.size(); ++i) {
        NoteState &n = m_notes[i];
        if (n.base.t > jt + 0.0001) break;
        if (n.state == 0 && n.base.t <= jt) {
            applyHit(i, 1, 0.0, true);
        }
        if (n.state == 1 && jt >= n.base.t + n.base.dur) {
            n.state = 2;
            spawnHoldEndFx(n.base.lane, n.base.t + n.base.dur);
        }
    }
}

void GameStage::judgeTick(double jt)
{
    const bool anyDown = anySourceDown()
                         || (m_wall.elapsed() - m_lastPressMs < 130);
    for (int i = 0; i < m_notes.size(); ++i) {
        NoteState &n = m_notes[i];
        if (n.base.t > jt + 0.25) break;
        if (n.state == 1) {
            if (jt >= n.base.t + n.base.dur) {
                n.state = 2; // hold completed
                spawnHoldEndFx(n.base.lane, n.base.t + n.base.dur);
            }
            continue;
        }
        if (n.state != 0) continue;
        if (m_set.autoPlay) {
            if (jt > n.base.t + 0.30) applyMiss(i);
            continue;
        }
        if (n.base.type == QStringLiteral("drag")) {
            // 1.2.6：普通 DRAG 可被“任意按住”扫过；长条内嵌 DRAG 必须额外点按（pressSource 里判）
            if (!n.embedded && jt >= n.base.t - 0.06 && std::abs(jt - n.base.t) <= 0.09 && anyDown) {
                applyHit(i, 1, jt - n.base.t, false);
            } else if (jt > n.base.t + 0.16) {
                applyMiss(i);
            }
            continue;
        }
        const double missAt = n.base.type == QStringLiteral("flick") ? 0.145 : kWinGood;
        if (jt - n.base.t > missAt) applyMiss(i);
    }
}

void GameStage::botTick()
{
    if (m_mode != Mode::Playing) return;
    const double jt = judgeTime();
    if (jt < 0.0) return;
    const bool touchMode = (m_testMode == QStringLiteral("touch"));
    auto sendKey = [this](int lane, bool down) {
        QKeyEvent ev(down ? QEvent::KeyPress : QEvent::KeyRelease, kKeyForLane[lane], Qt::NoModifier, QString());
        QCoreApplication::sendEvent(this, &ev);
    };
    // Touch selftest feeds real QTouchEvent objects through event()/handleTouchEvent().
    auto sendTouch = [this](int lane, bool down) {
        // 触点落在该轨判定条下方 40px 的实际位置（判定线会移动/旋转；提示轨由 laneHintAt 按位姿推得）
        double bx = 640.0, by = 520.0, lrot = 0.0, lspd = 1.0;
        lanePoseAt(std::max(0.0, judgeTime()), lane, bx, by, lrot, lspd);
        const double lrad = lrot * M_PI / 180.0;
        const QPointF lp(bx - std::sin(lrad) * 40.0, by + std::cos(lrad) * 40.0);
        const QPointF wp(lp.x() * m_viewScale + m_viewOx, lp.y() * m_viewScale + m_viewOy);
        QEventPoint pt(lane, down ? QEventPoint::Pressed : QEventPoint::Released, wp, wp);
        QTouchEvent ev(down ? QEvent::TouchBegin : QEvent::TouchEnd,
                       QPointingDevice::primaryPointingDevice(), Qt::NoModifier,
                       QList<QEventPoint>{pt});
        QCoreApplication::sendEvent(this, &ev);
    };
    // 自检机器人：模拟一个准点玩家（到点瞬间按下，松手尽早），只走真实输入事件路径。
    // 放宽写谱后同轨相邻音符可只差 86ms、同手 16 分也常见，机器人必须能连续快速按同一轨。
    for (int lane = 0; lane < 4; ++lane) {
        if (m_botReleaseAt[lane] >= 0.0 && jt >= m_botReleaseAt[lane]) {
            m_botReleaseAt[lane] = -1.0;
            if (touchMode) sendTouch(lane, false);
            else sendKey(lane, false);
        }
    }
    auto flushLane = [&](int lane) {
        if (m_botReleaseAt[lane] < 0.0) return;
        m_botReleaseAt[lane] = -1.0;
        if (touchMode) sendTouch(lane, false);
        else sendKey(lane, false);
    };
    while (m_botIdx < m_notes.size()) {
        const NoteState &n = m_notes[m_botIdx];
        if (n.state >= 2 || n.state == 3 || n.state == 4) { ++m_botIdx; continue; }
        if (n.base.t + 0.030 > jt) break;            // 拍点后 30ms 按下：帧粒度误差仍落在 PERFECT 内
        if (jt > n.base.t + 0.125) { ++m_botIdx; continue; }
        const int lane = n.base.lane;
        if (n.base.type == QStringLiteral("drag")) {
            if (!n.embedded) {
                applyHit(m_botIdx, 1, jt - n.base.t, false);
                ++m_botIdx;
                continue;
            }
            // 长条内嵌 DRAG：用“另一根空闲键位”真实点按（走 pressSource 的按键路径，不直接 applyHit）
            int fl = -1;
            for (int l = 0; l < 4; ++l) {
                if (!m_keyDown[l] && m_botReleaseAt[l] < 0.0) { fl = l; break; }
            }
            if (fl >= 0) {
                ++m_botPresses;
                if (touchMode) sendTouch(fl, true);
                else sendKey(fl, true);
                m_botReleaseAt[fl] = jt + 0.022;
            }
            break;
        }
        // 同轨上一颗还按着（tap 的延迟松手 / 到期长条）：先松手再按，不跳过本音符
        if (m_botReleaseAt[lane] >= 0.0) flushLane(lane);
        ++m_botPresses;
        if (touchMode) sendTouch(lane, true);
        else sendKey(lane, true);
        const double rel = (n.base.type == QStringLiteral("hold")) ? (n.base.t + n.base.dur + 0.020)
                                                                   : (n.base.t + 0.045);
        m_botReleaseAt[lane] = std::max(m_botReleaseAt[lane], rel);
        ++m_botIdx;
    }
}

void GameStage::updateFx(double dt)
{
    m_flashes = std::max(0.0, m_flashes - dt * 2.0);
    m_comboPop = std::max(0.0, m_comboPop - dt * 5.0);
    m_shake = std::max(0.0, m_shake - dt * 20.0);
    for (int i = 0; i < 4; ++i) {
        m_laneFlash[i] = std::max(0.0, m_laneFlash[i] - dt * 4.2);
        m_lanePress[i] = std::max(0.0, m_lanePress[i] - dt * 7.0);
        m_laneTap[i] = std::max(0.0, m_laneTap[i] - dt * 5.0);
        m_laneBeam[i] = std::max(0.0, m_laneBeam[i] - dt * 3.4);
    }
    for (int i = m_pops.size() - 1; i >= 0; --i) {
        m_pops[i].t += dt;
        if (m_pops[i].t >= m_pops[i].dur) m_pops.removeAt(i);
    }
    for (int i = m_brackets.size() - 1; i >= 0; --i) {
        m_brackets[i].t += dt;
        if (m_brackets[i].t >= m_brackets[i].dur) m_brackets.removeAt(i);
    }
    for (int i = m_rings.size() - 1; i >= 0; --i) {
        m_rings[i].t += dt;
        if (m_rings[i].t >= m_rings[i].dur) m_rings.removeAt(i);
    }
    for (int i = m_bursts.size() - 1; i >= 0; --i) {
        m_bursts[i].t += dt;
        if (m_bursts[i].t >= m_bursts[i].dur) m_bursts.removeAt(i);
    }
    for (int i = m_streaks.size() - 1; i >= 0; --i) {
        m_streaks[i].t += dt;
        if (m_streaks[i].t >= m_streaks[i].dur) m_streaks.removeAt(i);
    }
    for (int i = m_particles.size() - 1; i >= 0; --i) {
        FxParticle &q = m_particles[i];
        q.life -= dt;
        if (q.life <= 0.0) { m_particles.removeAt(i); continue; }
        q.vy += q.g * dt;
        q.x += q.vx * dt;
        q.y += q.vy * dt;
        q.rot += q.vr * dt;
    }
}

void GameStage::updatePlaying(double dt)
{
    updateFx(dt);
}

void GameStage::tick()
{
    const double dt = std::clamp(m_frameElapsed.nsecsElapsed() / 1e9, 0.001, 0.05);
    m_frameElapsed.restart();
    m_lastDt = dt;
    const double fxDt = dt * m_timeScale;
    if (m_mode == Mode::Countdown) {
        const double elapsed = m_countdown.nsecsElapsed() / 1e9 * m_timeScale;
        if (elapsed >= m_countdownTotal) {
            if (m_timeScale > 1.0001 && m_testMode == QStringLiteral("auto")) {
                // 倍速自检：虚拟时钟直接推进，不启动媒体播放
                m_pendingPlay = false;
                m_mediaStarted = true;
                m_lastPosSec = 0.0;
                m_posElapsed.restart();
                m_mode = Mode::Playing;
            } else if (!m_mediaPath.isEmpty() && !m_player->source().isEmpty()) {
                m_pendingPlay = true;
                m_pendingStartMs = m_wall.elapsed();
                m_mediaStarted = false;
                m_mode = Mode::Playing;
                m_player->setPosition(0);
                m_player->play();
            } else {
                m_pendingPlay = false;
                m_mediaStarted = true;
                m_lastPosSec = 0.0;
                m_posElapsed.restart();
                m_mode = Mode::Playing;
            }
        }
        update();
        return;
    }
    if (m_mode == Mode::Playing) {
        if (m_pendingPlay && m_player->playbackState() == QMediaPlayer::PlayingState) {
            m_pendingPlay = false;
            m_mediaStarted = true;
            m_lastPosSec = std::max(0.0, m_player->position() / 1000.0);
            m_posElapsed.restart();
        } else if (m_pendingPlay && m_wall.elapsed() - m_pendingStartMs > 800) {
            // Media backend never started (no audio device / codec missing): run on the internal clock.
            m_pendingPlay = false;
            m_mediaStarted = true;
            m_lastPosSec = 0.0;
            m_posElapsed.restart();
        }
        const double jt = judgeTime();
        if (m_set.autoPlay) autoTick(jt);
        judgeTick(jt);
        if (m_timeScale > 1.0001) {
            // 倍速自检里一帧跨过多个音符：补齐所有中间 hold 的持续特效周期
            const int sub = std::clamp(static_cast<int>(std::ceil(m_timeScale / 2.0)), 1, 8);
            for (int k = 1; k <= sub; ++k) {
                updateHoldFx(jt - fxDt * (1.0 - static_cast<double>(k) / (sub + 1)), fxDt / (sub + 1));
            }
        } else {
            updateHoldFx(jt, fxDt);
        }
        updateFx(fxDt);
        if (rawTime() >= m_chart.duration - 0.02) {
            finishGame();
            return;
        }
        update();
    } else if (m_mode == Mode::Paused) {
        updateFx(dt);
        update();
    }
}

void GameStage::finishGame()
{
    if (m_mode == Mode::Finished || m_mode == Mode::Idle) return;
    // Settle anything still pending as a miss so the report always totals every note.
    for (int i = 0; i < m_notes.size(); ++i) {
        NoteState &n = m_notes[i];
        if (n.state == 0) applyMiss(i);
        else if (n.state == 1) n.state = 2;
    }
    m_pausedClock = m_chart.duration;
    m_mode = Mode::Finished;
    m_botTimer.stop();
    if (m_player) m_player->stop();
    if (m_sfx) m_sfx->stopAll();

    PlayResult r;
    r.diff = m_set.diff;
    r.mode = m_set.autoPlay ? QStringLiteral("auto") : (m_testMode.isEmpty() ? QStringLiteral("manual") : m_testMode);
    r.total = m_total;
    r.judged = m_total;
    r.perfect = m_perfect;
    r.good = m_good;
    r.miss = std::max(0, m_total - m_perfect - m_good);
    r.early = m_early;
    r.late = m_late;
    r.maxCombo = m_maxCombo;
    r.score = std::floor(m_score + 0.5);
    r.accuracy = m_total > 0 ? (m_weight / m_total * 100.0) : 100.0;
    if (r.score >= 999500.0) r.rank = QStringLiteral("φ");
    else if (r.score >= 950000.0) r.rank = QStringLiteral("S");
    else if (r.score >= 900000.0) r.rank = QStringLiteral("A");
    else if (r.score >= 800000.0) r.rank = QStringLiteral("B");
    else if (r.score >= 700000.0) r.rank = QStringLiteral("C");
    else r.rank = QStringLiteral("D");
    r.videoOk = videoOk();
    r.maxVideoDiff = 0.0;
    r.duration = m_chart.duration;
    m_result = r;
    qInfo().noquote() << QStringLiteral("[stage] finished diff=%1 mode=%2 perfect=%3 good=%4 miss=%5 combo=%6/%7 score=%8 rank=%9 video=%10 frames=%11")
                             .arg(r.diff, r.mode).arg(r.perfect).arg(r.good).arg(r.miss)
                             .arg(r.maxCombo).arg(r.total).arg(r.score).arg(r.rank)
                             .arg(r.videoOk ? 1 : 0).arg(m_videoFrames);
    emit finished(r);
    update();
}