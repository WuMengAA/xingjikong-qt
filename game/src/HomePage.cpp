#include "HomePage.h"

#include "ChartData.h"
#include "Leaderboard.h"
#include "SongCatalog.h"
#include "ElaComboBox.h"
#include "ElaPushButton.h"
#include "ElaSpinBox.h"
#include "ElaText.h"
#include "ElaToggleSwitch.h"

#include <QCoreApplication>
#include <QDir>
#include <QFileInfo>
#include <QFontMetricsF>
#include <QKeyEvent>
#include <QLinearGradient>
#include <QPainter>
#include <QPainterPath>
#include <algorithm>
#include <cmath>

namespace {
const QColor kInk(10, 13, 12);
const QColor kGold(228, 255, 63);
const QColor kPaper(243, 245, 239);
const QColor kCard(255, 255, 252);
const QColor kDim(110, 122, 112);
const QColor kCyan(68, 190, 214);

const double kSpeeds[4] = {0.75, 1.0, 1.25, 1.5};

QFont fontOf(const QString &family, double px, int weight, double spacing = 0.0)
{
    QFont f(family);
    f.setPixelSize(std::max(6, static_cast<int>(std::lround(px))));
    f.setWeight(static_cast<QFont::Weight>(weight));
    if (spacing != 0.0) f.setLetterSpacing(QFont::AbsoluteSpacing, spacing);
    return f;
}

void txt(QPainter &p, const QString &s, double x, double y, double px, const QColor &c,
         const QString &fam, int weight, int align = Qt::AlignLeft | Qt::AlignBaseline, double spacing = 0.0)
{
    p.setFont(fontOf(fam, px, weight, spacing));
    p.setPen(c);
    const QFontMetricsF fm(p.font());
    double tx = x;
    double ty = y;
    const double w = fm.horizontalAdvance(s);
    if (align & Qt::AlignHCenter) tx = x - w / 2.0;
    else if (align & Qt::AlignRight) tx = x - w;
    if ((align & Qt::AlignVCenter) && !(align & Qt::AlignBaseline))
        ty = y + (fm.ascent() - fm.descent()) / 2.0;
    p.drawText(QPointF(tx, ty), s);
}

QPainterPath chamfer(double x, double y, double w, double h, double c)
{
    QPainterPath path;
    path.moveTo(x + c, y);
    path.lineTo(x + w - c, y);
    path.lineTo(x + w, y + c);
    path.lineTo(x + w, y + h - c);
    path.lineTo(x + w - c, y + h);
    path.lineTo(x + c, y + h);
    path.lineTo(x, y + h - c);
    path.lineTo(x, y + c);
    path.closeSubpath();
    return path;
}

struct Layout {
    QRectF hero;
    QRectF card;
    QRectF help;
    QRectF startBtn;
    QRectF fullBtn;
    QRectF rowLabel[5];
    QRectF rowCtrl[5];
    double leftColW = 520;
};

Layout computeLayout(const QSize &sz)
{
    Layout L;
    const double W = std::max(960, sz.width());
    const double H = std::max(600, sz.height());
    const double margin = 48.0;
    L.leftColW = std::clamp(W * 0.40, 420.0, 560.0);
    const double rightX = margin + L.leftColW + 36.0;
    const double rightW = W - rightX - margin;
    L.hero = QRectF(margin, 64, L.leftColW, L.leftColW * 9.0 / 16.0);
    L.card = QRectF(rightX, 64, rightW, std::clamp(H - 64 - 108, 430.0, 560.0));
    L.help = QRectF(margin, L.hero.bottom() + 150, L.leftColW, std::max(96.0, std::min(150.0, H - L.hero.bottom() - 150 - 96)));
    L.startBtn = QRectF(L.card.x() + 24, L.card.bottom() - 88, L.card.width() - 48, 56);
    L.fullBtn = QRectF(L.card.right() - 152, L.card.y() + 14, 128, 30);
    const double rowTop = L.card.y() + 86.0;
    const double rowH = std::min(62.0, (L.card.height() - 86.0 - 108.0) / 5.0);
    for (int i = 0; i < 5; ++i) {
        const double y = rowTop + i * rowH;
        L.rowLabel[i] = QRectF(L.card.x() + 60, y + 2, L.card.width() * 0.30, 30);
        L.rowCtrl[i] = QRectF(L.card.x() + L.card.width() * 0.40, y, L.card.width() * 0.54, 36);
    }
    return L;
}

QString diffCode(const QString &d) { return d == QStringLiteral("hard") ? QStringLiteral("hard") : QStringLiteral("standard"); }

QString fmtScoreOf(double s)
{
    const long long v = static_cast<long long>(std::floor(s + 0.5));
    QString d = QString::number(v);
    for (int i = d.size() - 3; i > 0; i -= 3) d.insert(i, QLatin1Char(','));
    return d;
}
int speedIndex(double s)
{
    int best = 1;
    double bd = 1e9;
    for (int i = 0; i < 4; ++i) {
        if (std::abs(kSpeeds[i] - s) < bd) { bd = std::abs(kSpeeds[i] - s); best = i; }
    }
    return best;
}
}

HomePage::HomePage(const GameSettings &settings, QWidget *parent)
    : QWidget(parent), m_settings(settings)
{
    setObjectName(QStringLiteral("HomePage"));
    setFocusPolicy(Qt::StrongFocus);
    setMinimumSize(960, 600);

    auto mkLabel = [this](const QString &t) {
        auto *l = new ElaText(t, 14, this);
        l->setIsBold(true);
        return l;
    };
    m_diffLabel = mkLabel(QStringLiteral("难度  DIFFICULTY"));
    m_speedLabel = mkLabel(QStringLiteral("速度  NOTE SPEED"));
    m_offsetLabel = mkLabel(QStringLiteral("延迟校准  OFFSET"));
    m_mvLabel = mkLabel(QStringLiteral("MV 背景  VIDEO"));
    m_autoLabel = mkLabel(QStringLiteral("自动演示  AUTOPLAY"));

    m_diffBox = new ElaComboBox(this);
    m_diffBox->addItem(QStringLiteral("STANDARD  Lv.7 · 641 键"));
    m_diffBox->addItem(QStringLiteral("HARD  Lv.10 · 1065 键"));
    m_diffBox->setFixedHeight(36);
    m_speedBox = new ElaComboBox(this);
    m_speedBox->addItem(QStringLiteral("0.75x  //  慢速熟悉"));
    m_speedBox->addItem(QStringLiteral("1.00x  //  标准"));
    m_speedBox->addItem(QStringLiteral("1.25x  //  高速"));
    m_speedBox->addItem(QStringLiteral("1.50x  //  极限"));
    m_speedBox->setFixedHeight(36);
    m_offsetBox = new ElaSpinBox(this);
    m_offsetBox->setRange(-300, 300);
    m_offsetBox->setSingleStep(5);
    m_offsetBox->setSuffix(QStringLiteral(" ms"));
    m_offsetBox->setFixedHeight(36);
    m_mvSwitch = new ElaToggleSwitch(this);
    m_autoSwitch = new ElaToggleSwitch(this);

    m_modeNote = new ElaText(QStringLiteral(""), 11, this);
    m_mvNote = new ElaText(QStringLiteral("MV 不可用时自动切换程序化舞台，不影响判定。"), 11, this);
    m_mvNote->setStyleSheet(QStringLiteral("color:#6E7A70;background:transparent;"));

    m_startBtn = new ElaPushButton(QStringLiteral("START  //  开始游戏  [ ENTER ]"), this);
    m_startBtn->setObjectName(QStringLiteral("btnStart"));
    m_startBtn->setFixedHeight(56);
    m_startBtn->setIsAccent(false);
    m_startBtn->setLightDefaultColor(kGold);
    m_startBtn->setLightHoverColor(QColor(238, 255, 120));
    m_startBtn->setLightPressColor(QColor(205, 232, 50));
    m_startBtn->setLightTextColor(kInk);
    connect(m_startBtn, &QPushButton::clicked, this, [this] {
        emit settingsChanged(currentSettings());
        emit startRequested(currentSettings());
    });

    m_fullBtn = new ElaPushButton(QStringLiteral("FULLSCREEN  F11"), this);
    m_fullBtn->setFixedHeight(30);
    connect(m_fullBtn, &QPushButton::clicked, this, &HomePage::fullscreenRequested);

    m_helpTitle = new ElaText(QStringLiteral("// 操作说明 · CONTROLS"), 12, this);
    m_helpBody = new ElaText(QStringLiteral("键盘  D / F / J / K 四轨  ·  触屏 任意位置分四列  ·  长条按住到尾  ·  黄色箭头轻扫  ·  小方块拖拽可任意键接住\n途中可按 ESC 或点右上角暂停；F11 全屏开关。"), 13, this);
    m_helpBody->setWordWrap(true);

    connect(m_diffBox, QOverload<int>::of(&QComboBox::currentIndexChanged), this, [this](int) { emitChanged(); });
    connect(m_speedBox, QOverload<int>::of(&QComboBox::currentIndexChanged), this, [this](int) { emitChanged(); });
    connect(m_offsetBox, QOverload<int>::of(&QSpinBox::valueChanged), this, [this](int) { emitChanged(); });
    connect(m_mvSwitch, &ElaToggleSwitch::toggled, this, [this](bool) { emitChanged(); });
    connect(m_autoSwitch, &ElaToggleSwitch::toggled, this, [this](bool) { emitChanged(); });

    applySettings(settings);
}

void HomePage::setSong(const SongEntry &song, const ChartData &chart)
{
    m_chart = chart;
    m_songId = song.id;
    m_poster = QImage();
    if (!song.posterPath.isEmpty()) m_poster.load(song.posterPath);
    if (m_poster.isNull() && m_songId == QStringLiteral("xiehehao")) {
        const QString appDir = QCoreApplication::applicationDirPath();
        for (const QString &rel : {QStringLiteral("/assets/poster.jpg"), QStringLiteral("/../assets/poster.jpg")}) {
            const QString path = QDir::cleanPath(appDir + rel);
            if (QFileInfo::exists(path)) { m_poster.load(path); break; }
        }
    }
    refreshStats();
    update();
}

void HomePage::applySettings(const GameSettings &s)
{
    m_settings = s;
    m_settings.playerName = cleanPlayerName(s.playerName);
    const QSignalBlocker b1(m_diffBox), b2(m_speedBox), b3(m_offsetBox), b4(m_mvSwitch), b5(m_autoSwitch);
    m_diffBox->setCurrentIndex(diffCode(s.diff) == QStringLiteral("hard") ? 1 : 0);
    m_speedBox->setCurrentIndex(speedIndex(s.speed));
    m_offsetBox->setValue(s.offsetMs);
    m_mvSwitch->setIsToggled(s.mv);
    m_autoSwitch->setIsToggled(s.autoPlay);
    refreshStats();
    update();
}

GameSettings HomePage::currentSettings() const
{
    GameSettings s = m_settings; // 保留设置页维护的 玩家名 / 音量 / 同步 等字段
    s.diff = m_diffBox->currentIndex() == 1 ? QStringLiteral("hard") : QStringLiteral("standard");
    s.speed = kSpeeds[std::clamp(m_speedBox->currentIndex(), 0, 3)];
    s.offsetMs = m_offsetBox->value();
    s.mv = m_mvSwitch->getIsToggled();
    s.autoPlay = m_autoSwitch->getIsToggled();
    return s;
}

void HomePage::refreshStats()
{
    const bool hard = m_diffBox->currentIndex() == 1;
    const QString stdText = QStringLiteral("STANDARD  ·  %1 键").arg(m_chart.standardNotes.size());
    const QString hardText = QStringLiteral("HARD  ·  %1 键").arg(m_chart.hardNotes.size());
    if (m_diffBox->count() >= 2) {
        if (m_diffBox->itemText(0) != stdText) m_diffBox->setItemText(0, stdText);
        if (m_diffBox->itemText(1) != hardText) m_diffBox->setItemText(1, hardText);
    }
    const int count = hard ? m_chart.hardNotes.size() : m_chart.standardNotes.size();
    m_modeNote->setText(QStringLiteral("当前谱面 %1 键 · 16 分音符网格 · %2 BPM · 时长 %3 秒")
                            .arg(count)
                            .arg(static_cast<int>(std::lround(m_chart.bpm)))
                            .arg(static_cast<int>(std::lround(m_chart.duration))));
    if (m_autoSwitch->getIsToggled())
        m_modeNote->setText(m_modeNote->text() + QStringLiteral("  ·  AUTOPLAY 演示（不计手动成绩）"));
    // 曲库切换曲目时，HARD 档若与 STANDARD 相同（导入谱只有一份）也照样可选。
}

void HomePage::emitChanged()
{
    refreshStats();
    emit settingsChanged(currentSettings());
}

void HomePage::resizeEvent(QResizeEvent *event)
{
    QWidget::resizeEvent(event);
    const Layout L = computeLayout(size());
    ElaText *labels[5] = {m_diffLabel, m_speedLabel, m_offsetLabel, m_mvLabel, m_autoLabel};
    QWidget *ctrls[5] = {m_diffBox, m_speedBox, m_offsetBox, m_mvSwitch, m_autoSwitch};
    for (int i = 0; i < 5; ++i) {
        labels[i]->setGeometry(L.rowLabel[i].toRect());
        if (i == 3 || i == 4) {
            ctrls[i]->setGeometry(static_cast<int>(L.rowCtrl[i].x() + 14), static_cast<int>(L.rowCtrl[i].y() + 2), 60, 32);
        } else {
            ctrls[i]->setGeometry(L.rowCtrl[i].toRect());
        }
    }
    m_modeNote->setGeometry(static_cast<int>(L.card.x() + 24), static_cast<int>(L.card.bottom() - 148),
                            static_cast<int>(L.card.width() - 48), 24);
    m_mvNote->setGeometry(static_cast<int>(L.help.x() + 16), static_cast<int>(L.help.bottom() - 28),
                          static_cast<int>(L.help.width() - 32), 20);
    m_helpTitle->setGeometry(static_cast<int>(L.help.x() + 16), static_cast<int>(L.help.y() + 12), 300, 22);
    m_helpBody->setGeometry(static_cast<int>(L.help.x() + 16), static_cast<int>(L.help.y() + 36),
                            static_cast<int>(L.help.width() - 32), static_cast<int>(L.help.height() - 68));
    m_startBtn->setGeometry(L.startBtn.toRect());
    m_fullBtn->setGeometry(L.fullBtn.toRect());
}

void HomePage::keyPressEvent(QKeyEvent *event)
{
    if (event->key() == Qt::Key_Return || event->key() == Qt::Key_Enter || event->key() == Qt::Key_Space) {
        emit settingsChanged(currentSettings());
        emit startRequested(currentSettings());
        event->accept();
        return;
    }
    if (event->key() == Qt::Key_F11) {
        emit fullscreenRequested();
        event->accept();
        return;
    }
    QWidget::keyPressEvent(event);
}

void HomePage::paintEvent(QPaintEvent *event)
{
    Q_UNUSED(event);
    QPainter p(this);
    p.setRenderHint(QPainter::Antialiasing, true);
    p.setRenderHint(QPainter::TextAntialiasing, true);
    const double W = width(), H = height();
    const Layout L = computeLayout(size());

    p.fillRect(rect(), kPaper);
    // Blueprint grid
    p.setPen(QPen(QColor(10, 13, 12, 12), 1.0));
    for (int x = 0; x <= W; x += 48) p.drawLine(QPointF(x, 0), QPointF(x, H));
    for (int y = 0; y <= H; y += 48) p.drawLine(QPointF(0, y), QPointF(W, y));

    // Top black identity bar
    p.setPen(Qt::NoPen);
    p.setBrush(kInk);
    p.drawRect(QRectF(0, 0, W, 38));
    p.setBrush(kGold);
    p.drawRect(QRectF(24, 13, 12, 12));
    txt(p, QStringLiteral("ENDFIELD INDUSTRIES // RHYTHM PROTOCOL"), 48, 24, 11, kGold,
        QStringLiteral("Consolas"), 700, Qt::AlignLeft | Qt::AlignBaseline, 0.6);
    txt(p, QStringLiteral("%1 BPM  ·  16TH GRID").arg(static_cast<int>(std::lround(m_chart.bpm))), W - 24, 24, 10.5,
        QColor(240, 244, 238, 190), QStringLiteral("Consolas"), 500, Qt::AlignRight | Qt::AlignBaseline);
    // Yellow hazard slash
    p.setBrush(kGold);
    QPolygonF slash;
    slash << QPointF(W - 360, 0) << QPointF(W - 320, 0) << QPointF(W - 336, 38) << QPointF(W - 376, 38);
    p.drawPolygon(slash);

    // Hero poster card
    p.setPen(QPen(kInk, 2.0));
    p.setBrush(QColor(10, 14, 13));
    p.drawRect(L.hero);
    const QRectF inner = L.hero.adjusted(2, 2, -2, -2);
    if (!m_poster.isNull()) {
        const double iw = m_poster.width(), ih = m_poster.height();
        const double targetAspect = inner.width() / inner.height();
        QRectF src(0, 0, iw, ih);
        if (iw / ih > targetAspect) {
            const double nw = ih * targetAspect;
            src = QRectF((iw - nw) / 2, 0, nw, ih);
        } else {
            const double nh = iw / targetAspect;
            src = QRectF(0, (ih - nh) / 2, iw, nh);
        }
        p.drawImage(inner, m_poster, src);
    } else {
        txt(p, m_chart.title, inner.right() - 20, inner.center().y(), 34, kGold,
            QStringLiteral("Microsoft YaHei UI"), 900, Qt::AlignRight | Qt::AlignBaseline);
    }
    QLinearGradient hg(0, inner.bottom() - 120, 0, inner.bottom());
    hg.setColorAt(0.0, QColor(5, 8, 8, 0));
    hg.setColorAt(1.0, QColor(5, 8, 8, 235));
    p.fillRect(inner, hg);
    p.setPen(Qt::NoPen);
    p.setBrush(kGold);
    p.drawRect(QRectF(inner.x() + 16, inner.bottom() - 45, 4, 30));
    txt(p, QStringLiteral("TRACK // ") + m_songId.toUpper(), inner.x() + 28, inner.bottom() - 32, 10.5, kGold,
        QStringLiteral("Consolas"), 700, Qt::AlignLeft | Qt::AlignBaseline, 0.5);
    {
        const QFontMetricsF fmSub(fontOf(QStringLiteral("Bahnschrift"), 14, 600));
        txt(p, fmSub.elidedText(m_chart.subtitle.isEmpty() ? m_chart.title : m_chart.subtitle, Qt::ElideRight, inner.width() - 48),
            inner.x() + 28, inner.bottom() - 12, 14, QColor(240, 244, 238, 230), QStringLiteral("Bahnschrift"), 600);
    }
    // 当前曲目当前难度的最佳成绩（来自本机排行榜）
    if (m_board && !m_songId.isEmpty()) {
        ScoreRecord best;
        const QString diff = m_diffBox->currentIndex() == 1 ? QStringLiteral("hard") : QStringLiteral("standard");
        const QRectF chip(inner.x() + 12, inner.y() + 10, 300, 28);
        p.setPen(Qt::NoPen);
        p.setBrush(QColor(5, 8, 8, 200));
        p.drawPath(chamfer(chip.x(), chip.y(), chip.width(), chip.height(), 6));
        const QString bestText = m_board->best(m_songId, diff, &best)
            ? QStringLiteral("BEST  %1  ·  %2  ·  %3").arg(fmtScoreOf(best.score), best.rank, best.player)
            : QStringLiteral("BEST  —  ·  暂无成绩记录");
        txt(p, bestText, chip.x() + 12, chip.center().y() + 4, 10.5, kGold, QStringLiteral("Consolas"), 700,
            Qt::AlignLeft | Qt::AlignBaseline, 0.4);
    }
    // Corner ticks
    p.setPen(QPen(kGold, 2.5));
    p.drawLine(QPointF(L.hero.left(), L.hero.top() + 22), QPointF(L.hero.left(), L.hero.top()));
    p.drawLine(QPointF(L.hero.left(), L.hero.top()), QPointF(L.hero.left() + 22, L.hero.top()));
    p.drawLine(QPointF(L.hero.right() - 22, L.hero.bottom()), QPointF(L.hero.right(), L.hero.bottom()));
    p.drawLine(QPointF(L.hero.right(), L.hero.bottom()), QPointF(L.hero.right(), L.hero.bottom() - 22));

    // Title block under hero
    const double ty = L.hero.bottom() + 54;
    txt(p, m_chart.title, 50, ty, 40, kInk, QStringLiteral("Microsoft YaHei UI"), 900);
    txt(p, m_chart.subtitle + QStringLiteral("  ///  4-KEY RHYTHM ACTION"), 52, ty + 26, 14, kDim,
        QStringLiteral("Bahnschrift"), 600, Qt::AlignLeft | Qt::AlignBaseline, 0.4);
    p.setPen(Qt::NoPen);
    p.setBrush(kInk);
    p.drawRect(QRectF(48, ty + 42, L.leftColW, 2));
    p.setBrush(kGold);
    p.drawRect(QRectF(48, ty + 42, 96, 6));
    txt(p, QStringLiteral("被控端插件 · 小游戏 / 音游  //  MV 同步 · 触屏四轨 · 键盘 D F J K"), 48, ty + 70, 12.5,
        kDim, QStringLiteral("Microsoft YaHei UI"), 600);

    // Help card
    p.setBrush(QColor(255, 255, 252, 180));
    p.setPen(QPen(QColor(10, 13, 12, 36), 1.0));
    p.drawRect(L.help);
    p.setPen(Qt::NoPen);
    p.setBrush(kCyan);
    p.drawRect(QRectF(L.help.x(), L.help.y(), 4, L.help.height()));

    // Config card
    p.setPen(QPen(kInk, 2.0));
    p.setBrush(kCard);
    p.drawRect(L.card);
    p.setPen(Qt::NoPen);
    p.setBrush(kInk);
    p.drawRect(QRectF(L.card.x(), L.card.y(), L.card.width(), 56));
    p.setBrush(kGold);
    p.drawRect(QRectF(L.card.x(), L.card.y(), 8, 56));
    txt(p, QStringLiteral("MISSION CONFIG // 谱面设置"), L.card.x() + 24, L.card.y() + 34, 15, kGold,
        QStringLiteral("Consolas"), 700, Qt::AlignLeft | Qt::AlignBaseline, 0.5);
    txt(p, QStringLiteral("TRACK"), L.card.x() + 270, L.card.y() + 34, 11, QColor(240, 244, 238, 140),
        QStringLiteral("Consolas"), 500);

    // Row separators + index numerals
    for (int i = 0; i < 5; ++i) {
        p.setPen(QPen(QColor(10, 13, 12, 28), 1.0));
        p.drawLine(QPointF(L.card.x() + 24, L.rowLabel[i].top() - 12),
                   QPointF(L.card.right() - 24, L.rowLabel[i].top() - 12));
        txt(p, QStringLiteral("0%1").arg(i + 1), L.card.x() + 24, L.rowLabel[i].y() + 22, 10, QColor(10, 13, 12, 90),
            QStringLiteral("Consolas"), 700);
    }

    if (m_mvSwitch->getIsToggled()) {
        txt(p, QStringLiteral("ON  //  MV 联动"), L.rowCtrl[3].x() + 88, L.rowCtrl[3].y() + 24, 12, kInk,
            QStringLiteral("Microsoft YaHei UI"), 600);
    } else {
        txt(p, QStringLiteral("OFF //  纯程序化舞台"), L.rowCtrl[3].x() + 88, L.rowCtrl[3].y() + 24, 12, kDim,
            QStringLiteral("Microsoft YaHei UI"), 600);
    }
    if (m_autoSwitch->getIsToggled()) {
        txt(p, QStringLiteral("ON  //  自动演示"), L.rowCtrl[4].x() + 88, L.rowCtrl[4].y() + 24, 12, kInk,
            QStringLiteral("Microsoft YaHei UI"), 600);
    } else {
        txt(p, QStringLiteral("OFF //  手动游玩"), L.rowCtrl[4].x() + 88, L.rowCtrl[4].y() + 24, 12, kDim,
            QStringLiteral("Microsoft YaHei UI"), 600);
    }

    // START bracket decor
    p.setPen(QPen(kInk, 2.5));
    const QRectF sb = L.startBtn;
    p.drawLine(QPointF(sb.left() - 8, sb.top() + 16), QPointF(sb.left() - 8, sb.top()));
    p.drawLine(QPointF(sb.left() - 8, sb.top()), QPointF(sb.left() + 16, sb.top()));
    p.drawLine(QPointF(sb.right() - 16, sb.bottom()), QPointF(sb.right() + 8, sb.bottom()));
    p.drawLine(QPointF(sb.right() + 8, sb.bottom()), QPointF(sb.right() + 8, sb.bottom() - 16));
    txt(p, QStringLiteral("READY // 点击 START 或按 ENTER 开始  ·  ESC 暂停"), L.card.x() + 28, L.card.bottom() - 104, 11,
        kDim, QStringLiteral("Microsoft YaHei UI"), 500);

    // Bottom ticker
    p.setPen(Qt::NoPen);
    p.setBrush(kInk);
    p.drawRect(QRectF(0, H - 30, W, 30));
    p.setBrush(kGold);
    p.drawRect(QRectF(0, H - 30, 6, 30));
    txt(p, QStringLiteral("ENDFIELD RHYTHM PROTOCOL v1.2.7  //  星集控 Stelarith-control-qt 被控端插件  //  TAP · HOLD · FLICK · DRAG  //  TOUCH & KEYBOARD"),
        24, H - 11, 10.5, QColor(240, 244, 238, 180), QStringLiteral("Consolas"), 500, Qt::AlignLeft | Qt::AlignBaseline, 0.4);
    txt(p, QStringLiteral("PLUGIN ID: game"), W - 24, H - 11, 10.5, kGold, QStringLiteral("Consolas"), 700,
        Qt::AlignRight | Qt::AlignBaseline, 0.4);
}