#include "MainWindow.h"

#include "ChartEditor.h"
#include "GameData.h"
#include "GameStage.h"
#include "HomePage.h"
#include "LeaderboardPage.h"
#include "LibraryPage.h"
#include "PluginLink.h"
#include "ResultPage.h"
#include "SettingsPage.h"
#include "SyncPage.h"
#include "SyncService.h"
#include "UiStyle.h"

#include "ElaPushButton.h"

#include <QApplication>
#include <QBoxLayout>
#include <QCloseEvent>
#include <QCoreApplication>
#include <QDateTime>
#include <QDebug>
#include <QDir>
#include <QFile>
#include <QFileDialog>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QMessageBox>
#include <QPainter>
#include <QResizeEvent>
#include <QScreen>
#include <QStackedWidget>
#include <QStandardPaths>
#include <QTimer>

namespace {
QString findAsset(const QString &rel)
{
    const QString appDir = QCoreApplication::applicationDirPath();
    for (const QString &prefix : {QStringLiteral("/"), QStringLiteral("/../")}) {
        const QString p = QDir::cleanPath(appDir + prefix + rel);
        if (QFileInfo::exists(p)) return p;
    }
    return QString();
}
} // namespace

// 左侧导航栏（只负责画品牌区与摆 ElaPushButton；按钮本身是 Ela 原生控件）。
class NavBar : public QWidget
{
public:
    explicit NavBar(QWidget *parent = nullptr) : QWidget(parent) { setFixedWidth(196); }
    void setButtons(const QVector<ElaPushButton *> &btns)
    {
        m_btns = btns;
        relayout();
    }
    void setStatus(const QString &text, bool conn)
    {
        m_status = text;
        m_conn = conn;
        update();
    }

protected:
    void resizeEvent(QResizeEvent *event) override
    {
        QWidget::resizeEvent(event);
        relayout();
    }
    void paintEvent(QPaintEvent *event) override
    {
        Q_UNUSED(event);
        QPainter p(this);
        p.setRenderHint(QPainter::Antialiasing, true);
        p.setRenderHint(QPainter::TextAntialiasing, true);
        const double W = width(), H = height();
        p.fillRect(rect(), QColor(8, 11, 10));
        // 顶部金条 + 品牌
        p.setPen(Qt::NoPen);
        p.setBrush(Ui::kGold);
        p.drawRect(QRectF(0, 0, W, 4));
        p.setBrush(Ui::kGold);
        p.drawRect(QRectF(16, 26, 12, 12));
        Ui::txt(p, QStringLiteral("ENDFIELD"), 16, 66, 19, Ui::kGold, QStringLiteral("Bahnschrift"), 900, Qt::AlignLeft | Qt::AlignBaseline, 1.2);
        Ui::txt(p, QStringLiteral("RHYTHM PROTOCOL // 音游"), 16, 86, 10, QColor(228, 236, 230, 170), QStringLiteral("Microsoft YaHei UI"), 600);
        p.setPen(QPen(QColor(240, 244, 238, 34), 1.0));
        p.drawLine(QPointF(16, 108), QPointF(W - 16, 108));
        Ui::txt(p, QStringLiteral("NAVIGATION"), 16, 138, 9.5, QColor(228, 236, 230, 130), QStringLiteral("Consolas"), 700,
                Qt::AlignLeft | Qt::AlignBaseline, 1.2);

        // 底部状态
        const double by = H - 74.0;
        p.setPen(QPen(QColor(240, 244, 238, 34), 1.0));
        p.drawLine(QPointF(16, by - 14), QPointF(W - 16, by - 14));
        p.setPen(Qt::NoPen);
        p.setBrush(m_conn ? Ui::kGold : QColor(130, 142, 134));
        p.drawEllipse(QPointF(22, by + 6), 4.5, 4.5);
        Ui::txt(p, m_status, 34, by + 10, 10.5, QColor(228, 236, 230, 210), QStringLiteral("Microsoft YaHei UI"), 600);
        Ui::txt(p, QStringLiteral("v1.2.7  ·  PLUGIN ID: game"), 16, H - 18, 9.5, QColor(228, 236, 230, 120),
                QStringLiteral("Consolas"), 500, Qt::AlignLeft | Qt::AlignBaseline, 0.3);
    }

private:
    QVector<ElaPushButton *> m_btns;
    QString m_status;
    bool m_conn = false;

    void relayout()
    {
        int y = 152;
        for (ElaPushButton *b : m_btns) {
            b->setGeometry(14, y, width() - 28, 46);
            y += 54;
        }
    }
};

MainWindow::MainWindow(const GameSettings &settings, const CliOptions &cli, QWidget *parent)
    : ElaWindow(parent),
      m_settings(settings),
      m_cli(cli),
      m_catalog(findAsset(QStringLiteral("assets/chart.json")), findAsset(QStringLiteral("assets/poster.jpg")),
                findAsset(QStringLiteral("data/mv_av.mp4")))
{
    setWindowTitle(QStringLiteral("星集控 · ENDFIELD RHYTHM 音游插件"));
    setIsNavigationBarEnable(false);
    setAppBarHeight(m_appBarH);
    setIsDefaultClosed(true);

    m_settings.playerName = cleanPlayerName(m_settings.playerName);

    // 宿主桥先建：SyncService / 页面 / action 都要挂到它上面。
    QString manifest = m_cli.manifestPath;
    if (manifest.isEmpty()) {
        const QString appDir = QCoreApplication::applicationDirPath();
        // 开发布局 manifest 与 exe 同级（build/）；.xjk 包布局 exe 在 bin/，manifest 在包根（../）。
        for (const QString &rel : {QStringLiteral("/manifest.json"), QStringLiteral("/../manifest.json")}) {
            const QString candidate = QDir::cleanPath(appDir + rel);
            if (QFileInfo::exists(candidate)) { manifest = candidate; break; }
        }
    }
    m_link = new PluginLink(manifest, this);

    m_catalog.rescan();
    m_board.setFilePath(GameData::file(QStringLiteral("leaderboard.json")));
    m_board.load();

    buildUi();

    if (m_cli.haveDiff)
        m_settings.diff = (m_cli.diff == QStringLiteral("hard")) ? QStringLiteral("hard") : QStringLiteral("standard");
    if (m_cli.autoPlay) m_settings.autoPlay = true;
    applySettingsEverywhere(m_settings);

    QString want = m_songId;
    if (!m_cli.songId.isEmpty() && m_catalog.find(m_cli.songId)) want = m_cli.songId;
    if (want.isEmpty()) want = m_catalog.builtinId();
    refreshLibrary(want);
    if (m_songId.isEmpty()) {
        const QVector<SongEntry> &songs = m_catalog.songs();
        if (!songs.isEmpty()) activateSong(songs.first().id);
    }
    showPage(Home);

    resize(1280, 760);
    if (const QScreen *scr = QGuiApplication::primaryScreen()) {
        const QRect avail = scr->availableGeometry();
        if (avail.width() < 1320 || avail.height() < 800) {
            resize(std::min(1280, avail.width() - 40), std::min(760, avail.height() - 40));
            move(avail.center().x() - width() / 2, avail.center().y() - height() / 2);
        } else {
            moveToCenter();
        }
    }
    QTimer::singleShot(250, this, &MainWindow::beginCliFlow);
}

void MainWindow::buildUi()
{
    auto *root = new QWidget(this);
    auto *lay = new QHBoxLayout(root);
    lay->setContentsMargins(0, 0, 0, 0);
    lay->setSpacing(0);

    m_nav = new NavBar(root);
    lay->addWidget(m_nav);

    m_stack = new QStackedWidget(root);
    lay->addWidget(m_stack, 1);

    // 页面顺序必须与 Page 枚举一致（Home, Library, Ranking, Settings, Sync, Stage, Result）。
    m_home = new HomePage(m_settings, m_stack);
    m_home->setLeaderboard(&m_board);
    m_library = new LibraryPage(m_stack);
    m_library->setLeaderboard(&m_board);
    m_boardPage = new LeaderboardPage(m_stack);
    m_boardPage->setBoard(&m_board);
    m_settingsPage = new SettingsPage(m_settings, m_stack);
    m_sync = new SyncService(m_link, this);
    m_sync->setEnabled(m_settings.syncEnabled);
    m_syncPage = new SyncPage(m_sync, m_settings.playerName, m_stack);
    m_editor = new ChartEditorPage(m_stack);
    m_stage = new GameStage(m_stack);
    m_resultPage = new ResultPage(m_stack);

    m_stack->addWidget(m_home);
    m_stack->addWidget(m_library);
    m_stack->addWidget(m_boardPage);
    m_stack->addWidget(m_settingsPage);
    m_stack->addWidget(m_syncPage);
    m_stack->addWidget(m_editor);
    m_stack->addWidget(m_stage);
    m_stack->addWidget(m_resultPage);

    // 左侧导航按钮（ElaPushButton）
    const QString labels[6] = {
        QStringLiteral("主界面  HOME"),
        QStringLiteral("曲库中心  LIBRARY"),
        QStringLiteral("排行榜  RANKING"),
        QStringLiteral("设置  SETTINGS"),
        QStringLiteral("同步星集控  SYNC"),
        QStringLiteral("写谱  EDITOR"),
    };
    for (int i = 0; i < 6; ++i) {
        auto *b = new ElaPushButton(labels[i], m_nav);
        b->setIsAccent(false);
        b->setCursor(Qt::PointingHandCursor);
        QFont f = b->font();
        f.setPixelSize(13);
        f.setWeight(QFont::DemiBold);
        b->setFont(f);
        connect(b, &QPushButton::clicked, this, [this, i] { showPage(i); });
        m_navBtns.append(b);
    }
    m_nav->setButtons(m_navBtns);

    setCentralCustomWidget(root);
    // ElaCentralStackedWidget 的 QVBoxLayout 里除了自定义页还有一个空 QStackedWidget；
    // 不设置 stretch 的话自定义页只会拿到自己的最小高度（600），底部留白。
    if (QWidget *host = root->parentWidget()) {
        if (auto *box = qobject_cast<QBoxLayout *>(host->layout())) {
            box->setStretchFactor(root, 1);
            for (int i = 0; i < box->count(); ++i) {
                if (QWidget *w = box->itemAt(i)->widget()) {
                    if (w != root) box->setStretchFactor(w, 0);
                }
            }
        }
    }

    // ---- 主界面 ----
    connect(m_home, &HomePage::startRequested, this, [this](const GameSettings &s) {
        applySettingsEverywhere(s);
        saveGameSettings(m_settings);
        startGame(m_settings);
    });
    connect(m_home, &HomePage::settingsChanged, this, [this](const GameSettings &s) { applySettingsEverywhere(s); });
    connect(m_home, &HomePage::fullscreenRequested, this, &MainWindow::toggleFullscreen);

    // ---- 曲库中心 ----
    connect(m_library, &LibraryPage::selectionChanged, this, [this](const QString &id) {
        if (id != m_songId) activateSong(id);
    });
    connect(m_library, &LibraryPage::playRequested, this, [this](const QString &id) {
        activateSong(id);
        if (m_songId == id) startGame(m_settings);
    });
    connect(m_library, &LibraryPage::importRequested, this, &MainWindow::onImportRequested);
    connect(m_library, &LibraryPage::removeRequested, this, &MainWindow::onRemoveRequested);
    connect(m_library, &LibraryPage::refreshRequested, this, [this] {
        m_catalog.rescan();
        if (!m_catalog.find(m_songId)) {
            m_songId.clear();
            activateSong(m_catalog.builtinId());
        }
        refreshLibrary(m_songId.isEmpty() ? m_catalog.builtinId() : m_songId);
        m_boardPage->reload(m_catalog.songs());
        m_library->toast(QStringLiteral("曲库已刷新：共 %1 首").arg(m_catalog.songs().size()));
    });

    // ---- 排行榜 ----
    connect(m_boardPage, &LeaderboardPage::recordCleared, this, [this] {
        m_home->update();
        m_library->update();
    });

    // ---- 设置 ----
    connect(m_settingsPage, &SettingsPage::settingsChanged, this, [this](const GameSettings &s) {
        applySettingsEverywhere(s);
    });

    // ---- 同步星集控 ----
    connect(m_syncPage, &SyncPage::syncEnabledChanged, this, [this](bool on) {
        if (m_settings.syncEnabled == on) return;
        m_settings.syncEnabled = on;
        saveGameSettings(m_settings);
        m_home->applySettings(m_settings);
        m_settingsPage->applySettings(m_settings);
        m_stage->applySettings(m_settings);
        updateNav();
    });
    connect(m_link, &PluginLink::welcomeChanged, this, [this](bool ok) {
        if (m_sync && ok) m_sync->flush();
        updateNav();
    });

    // ---- 写谱器（PhiEdit 风格）----
    connect(m_editor, &ChartEditorPage::songPicked, this, [this](const QString &id, const QString &diff) {
        const QString d = diff == QStringLiteral("hard") ? QStringLiteral("hard") : QStringLiteral("standard");
        m_settings.diff = d;
        saveGameSettings(m_settings);
        if (id != m_songId) activateSong(id);
        if (m_songId == id) m_editor->setSong(m_current, m_chart, d);
    });
    connect(m_editor, &ChartEditorPage::saved, this, [this](const QString &outId) {
        const QString d = m_editor->diff();
        m_catalog.rescan();
        refreshLibrary(outId);
        // 强制重读刚写盘的谱面（activateSong 同曲会早退）
        m_songId.clear();
        activateSong(outId);
        m_editor->setSongs(m_catalog.songs(), outId);
        if (m_songId == outId) m_editor->setSong(m_current, m_chart, d);
    });
    connect(m_editor, &ChartEditorPage::playRequested, this, [this](const QString &id, const QString &diff) {
        const QString d = diff == QStringLiteral("hard") ? QStringLiteral("hard") : QStringLiteral("standard");
        if (id != m_songId) activateSong(id);
        if (m_songId != id) return;
        m_settings.diff = d;
        applySettingsEverywhere(m_settings);
        startGame(m_settings);
    });
    connect(m_editor, &ChartEditorPage::backRequested, this, [this] { showPage(Library); });

    // ---- 舞台 / 结算 ----
    connect(m_stage, &GameStage::finished, this, &MainWindow::handleFinished);
    connect(m_stage, &GameStage::exitRequested, this, [this] { showHome(); });
    connect(m_stage, &GameStage::fullscreenRequested, this, &MainWindow::toggleFullscreen);
    connect(m_resultPage, &ResultPage::retryRequested, this, [this] {
        m_stack->setCurrentIndex(Stage);
        m_page = Stage;
        m_nav->hide();
        m_stage->retryRun();
        m_stage->setFocus();
    });
    connect(m_resultPage, &ResultPage::backRequested, this, &MainWindow::showHome);

    // ---- 宿主 action / status ----
    m_link->setStatusProvider([this] {
        QJsonObject o{{QStringLiteral("page"), pageName()},
                      {QStringLiteral("songId"), m_songId},
                      {QStringLiteral("trackCount"), m_catalog.songs().size()},
                      {QStringLiteral("leaderboardRecords"), m_board.totalCount()},
                      {QStringLiteral("sync"), m_sync ? m_sync->statusJson(QStringLiteral("plugin-host")) : QJsonObject{}}};
        return o;
    });
    m_link->setActionHandler(QStringLiteral("game.sync"), [this](const QJsonObject &) {
        if (m_sync && m_settings.syncEnabled) m_sync->flush();
        return QJsonObject{{QStringLiteral("result"), QStringLiteral("ok")},
                           {QStringLiteral("data"), m_sync ? m_sync->statusJson(QStringLiteral("plugin-host")) : QJsonObject{}}};
    });
    m_link->setActionHandler(QStringLiteral("game.leaderboard"), [this](const QJsonObject &p) {
        const QString sid = p.value(QStringLiteral("songId")).toString(m_songId);
        const QString diff = p.value(QStringLiteral("diff")).toString(m_settings.diff);
        const int limit = qBound(1, p.value(QStringLiteral("limit")).toInt(10), 50);
        QJsonArray arr;
        const QVector<ScoreRecord> rows = m_board.top(sid, diff, limit);
        for (const ScoreRecord &r : rows) arr.append(r.toJson());
        return QJsonObject{{QStringLiteral("result"), QStringLiteral("ok")},
                           {QStringLiteral("data"), QJsonObject{{QStringLiteral("songId"), sid},
                                                                {QStringLiteral("diff"), diff},
                                                                {QStringLiteral("entries"), arr}}}};
    });
    if (m_link->isPluginLaunched()) m_link->connectToHost();

    m_boardPage->reload(m_catalog.songs());
    m_library->setSongs(m_catalog.songs(), QString());
}

void MainWindow::activateSong(const QString &songId)
{
    const SongEntry *e = m_catalog.find(songId);
    if (!e) return;
    if (songId == m_songId && !m_chart.standardNotes.isEmpty()) return;
    ChartData c;
    QString err;
    if (e->chartPath.isEmpty() || !c.load(e->chartPath, &err)) {
        qWarning().noquote() << "[song] load failed:" << songId << err;
        if (m_library) m_library->toast(QStringLiteral("曲目加载失败：") + (err.isEmpty() ? QStringLiteral("缺少谱面文件") : err), true);
        return;
    }
    m_current = *e;
    m_chart = c;
    m_songId = songId;
    m_home->setSong(m_current, m_chart);
    m_resultPage->setSong(m_current, m_chart);
    m_stage->setSong(m_chart, e->mvPath);
    m_library->setSelectedSong(songId);
    updateNav();
    qInfo().noquote() << "[song] active" << songId << "title=" << m_chart.title
                      << "standard=" << m_chart.standardNotes.size() << "hard=" << m_chart.hardNotes.size()
                      << "mv=" << (e->mvPath.isEmpty() ? QStringLiteral("none") : e->mvPath);
}

void MainWindow::applySettingsEverywhere(const GameSettings &raw)
{
    m_settings = raw;
    m_settings.playerName = cleanPlayerName(m_settings.playerName);
    m_settings.volume = qBound(0, m_settings.volume, 100);
    m_settings.offsetMs = qBound(-300, m_settings.offsetMs, 300);
    saveGameSettings(m_settings);
    m_home->applySettings(m_settings);
    m_settingsPage->applySettings(m_settings);
    if (m_sync) m_sync->setEnabled(m_settings.syncEnabled);
    m_syncPage->setEnabledState(m_settings.syncEnabled);
    m_syncPage->setPlayerName(m_settings.playerName);
    m_stage->applySettings(m_settings);
    updateNav();
}

void MainWindow::refreshLibrary(const QString &selectId)
{
    m_library->setSongs(m_catalog.songs(), selectId);
    m_boardPage->reload(m_catalog.songs());
}

void MainWindow::onImportRequested()
{
    QString start = QStandardPaths::writableLocation(QStandardPaths::MusicLocation);
    if (start.isEmpty() || !QDir(start).exists()) start = QDir::homePath();
    const QString folder = QFileDialog::getExistingDirectory(this, QStringLiteral("选择歌曲文件夹（内含 chart.json）"), start);
    if (folder.isEmpty()) return;
    QString err, newId;
    if (!m_catalog.importFolder(folder, &err, &newId)) {
        m_library->toast(QStringLiteral("导入失败：") + err, true);
        return;
    }
    refreshLibrary(newId);
    activateSong(newId);
    m_library->setSelectedSong(newId);
    m_library->toast(QStringLiteral("已导入曲目：%1").arg(newId));
    qInfo().noquote() << "[library] imported" << newId << "from" << folder;
}

void MainWindow::onRemoveRequested(const QString &songId)
{
    const SongEntry *e = m_catalog.find(songId);
    if (!e || e->builtin) {
        m_library->toast(QStringLiteral("内置曲目不可移出曲库"), true);
        return;
    }
    const auto ret = QMessageBox::question(this, QStringLiteral("移出曲库"),
                                           QStringLiteral("确定把「%1」移出曲库吗？\n只删除曲库目录里的副本，不会动原始文件夹。").arg(e->title),
                                           QMessageBox::Yes | QMessageBox::No, QMessageBox::No);
    if (ret != QMessageBox::Yes) return;
    QString err;
    if (!m_catalog.removeCustom(songId, &err)) {
        m_library->toast(QStringLiteral("移出失败：") + err, true);
        return;
    }
    const bool wasCurrent = (songId == m_songId);
    const QString fallback = m_catalog.builtinId();
    refreshLibrary(wasCurrent ? fallback : m_songId);
    if (wasCurrent) {
        m_songId.clear();
        m_chart = ChartData();
        activateSong(fallback);
    }
    m_library->toast(QStringLiteral("已移出曲库：%1").arg(songId));
    qInfo().noquote() << "[library] removed" << songId;
}

QString MainWindow::pageName() const
{
    switch (m_page) {
    case Home: return QStringLiteral("home");
    case Library: return QStringLiteral("library");
    case Ranking: return QStringLiteral("leaderboard");
    case Settings: return QStringLiteral("settings");
    case Sync: return QStringLiteral("sync");
    case Editor: return QStringLiteral("editor");
    case Stage: return QStringLiteral("stage");
    case Result: return QStringLiteral("result");
    }
    return QStringLiteral("home");
}

void MainWindow::updateNav()
{
    for (int i = 0; i < m_navBtns.size(); ++i) {
        ElaPushButton *b = m_navBtns[i];
        const bool sel = (i == static_cast<int>(m_page));
        b->setLightDefaultColor(sel ? Ui::kGold : QColor(18, 24, 22));
        b->setLightHoverColor(sel ? QColor(238, 255, 120) : QColor(34, 44, 40));
        b->setLightPressColor(sel ? QColor(205, 232, 50) : QColor(8, 12, 11));
        b->setLightTextColor(sel ? Ui::kInk : QColor(228, 236, 230));
    }
    if (m_nav) {
        const bool conn = m_sync && m_sync->hostConnected();
        const bool launched = m_link && m_link->isPluginLaunched();
        m_nav->setStatus(conn ? QStringLiteral("星集控 · 已连接") : (launched ? QStringLiteral("星集控 · 等待握手") : QStringLiteral("独立运行 · 未连宿主")), conn);
    }
}

void MainWindow::showPage(int page)
{
    m_page = static_cast<Page>(page);
    switch (m_page) {
    case Home:
        m_home->applySettings(m_settings);
        break;
    case Library:
        m_library->setSongs(m_catalog.songs(), m_songId);
        m_library->setSelectedSong(m_songId);
        break;
    case Ranking:
        m_boardPage->reload(m_catalog.songs());
        m_boardPage->setFilter(m_songId, m_settings.diff);
        break;
    case Settings:
        m_settingsPage->applySettings(m_settings);
        break;
    case Sync:
        m_syncPage->setEnabledState(m_settings.syncEnabled);
        m_syncPage->setPlayerName(m_settings.playerName);
        break;
    case Editor: {
        m_editor->setSongs(m_catalog.songs(), m_songId);
        const bool same = !m_songId.isEmpty() && m_editor->songId() == m_songId && m_editor->diff() == m_settings.diff;
        if (!same) m_editor->setSong(m_current, m_chart, m_settings.diff);
        break;
    }
    default:
        break;
    }
    m_stack->setCurrentIndex(page);
    m_nav->setVisible(page <= Editor);
    updateNav();
    if (QWidget *w = m_stack->currentWidget()) w->setFocus();
}

void MainWindow::showHome()
{
    if (m_stage && m_stage->mode() != GameStage::Mode::Idle) m_stage->abortRun();
    showPage(Home);
}

void MainWindow::startGame(const GameSettings &s, const QString &testMode, double seekSec)
{
    m_stage->applySettings(s);
    m_stage->setTimeScale(testMode == QStringLiteral("auto") ? m_cli.timeScale : 1.0);
    m_page = Stage;
    m_stack->setCurrentIndex(Stage);
    m_nav->hide();
    m_stage->startRun(s.autoPlay || testMode == QStringLiteral("auto"), seekSec, testMode);
    m_stage->setFocus();
}

QString MainWindow::recordManualScore(const PlayResult &r, int *rankOut, int *countOut, bool *newBestOut)
{
    int rank = 0;
    bool newBest = false;
    ScoreRecord prev;
    const bool hadBest = m_board.best(m_songId, r.diff, &prev);
    const QString title = m_current.title.isEmpty() ? m_chart.title : m_current.title;
    const ScoreRecord rec = LeaderboardStore::makeRecord(m_songId, title, r, m_settings.playerName,
                                                         QDateTime::currentMSecsSinceEpoch());
    rank = m_board.add(rec);
    const int count = m_board.countFor(m_songId, r.diff);
    newBest = !hadBest || rec.score > prev.score + 1e-6;
    if (rankOut) *rankOut = rank;
    if (countOut) *countOut = count;
    if (newBestOut) *newBestOut = newBest;

    QString syncNote;
    if (m_settings.syncEnabled) {
        const bool conn = m_sync && m_sync->hostConnected();
        if (m_sync) m_sync->enqueueScore(rec);
        if (!conn) syncNote = QStringLiteral("SYNC // 已入队 · 等待星集控宿主（%1 条）").arg(m_sync ? m_sync->pendingCount() : 0);
        else if (m_sync && m_sync->pendingCount() == 0) syncNote = QStringLiteral("SYNC // 已推送至星集控灵动岛");
        else syncNote = QStringLiteral("SYNC // 队列仍有 %1 条未推送").arg(m_sync ? m_sync->pendingCount() : 0);
    } else {
        syncNote = QStringLiteral("SYNC // 已在设置中关闭");
    }
    qInfo().noquote() << "[leaderboard] manual run" << m_songId << r.diff << "rank=" << rank << "of" << count
                      << "newBest=" << newBest << "sync=" << syncNote;
    m_library->update();
    m_boardPage->refresh();
    return syncNote;
}

void MainWindow::handleFinished(const PlayResult &r)
{
    if (!m_cli.testMode.isEmpty() && m_cli.testMode == m_stage->testMode()) {
        bool ok = (r.miss == 0) && (r.perfect + r.good == r.total);
        if (m_cli.testMode == QStringLiteral("auto")) ok = ok && r.perfect == r.total && r.score >= 999999 && r.rank == QStringLiteral("φ");
        if (r.total <= 0) ok = false;
        QString note = QStringLiteral("videoOk=%1 framesSyncUnknown").arg(r.videoOk ? 1 : 0);
        if (m_cli.record) {
            int rk = 0, ct = 0;
            bool nb = false;
            const QString sn = recordManualScore(r, &rk, &ct, &nb);
            note += QStringLiteral(" recorded rank=%1/%2 newBest=%3 ").arg(rk).arg(ct).arg(nb ? 1 : 0) + sn;
        }
        writeTestResult(r, ok, note);
        return;
    }

    int rank = 0, count = 0;
    bool newBest = false;
    QString syncNote;
    if (r.mode == QStringLiteral("manual")) {
        syncNote = recordManualScore(r, &rank, &count, &newBest);
    } else {
        syncNote = m_settings.autoPlay ? QStringLiteral("SYNC // 演示模式不入榜") : QStringLiteral("SYNC // 未入榜");
    }

    m_resultPage->setResult(r, m_settings, rank, count, newBest, syncNote);
    m_page = Result;
    m_stack->setCurrentIndex(Result);
    m_nav->hide();
    m_resultPage->setFocus();
    m_resultPage->captureAfterShown();

    if (!m_cli.shotPath.isEmpty() && m_cli.shot == QStringLiteral("result")) {
        const QString path = m_cli.shotPath;
        QTimer::singleShot(1100, this, [this, path] {
            const bool saved = grab().save(path);
            qInfo().noquote() << "[shot] result" << path << (saved ? "saved" : "FAILED");
            QCoreApplication::exit(saved ? 0 : 3);
        });
    }
}

void MainWindow::writeTestResult(const PlayResult &r, bool ok, const QString &note)
{
    if (m_testDone) return;
    m_testDone = true;
    QJsonObject o = r.toJson();
    o.insert(QStringLiteral("test"), m_cli.testMode);
    o.insert(QStringLiteral("ok"), ok);
    o.insert(QStringLiteral("note"), note);
    o.insert(QStringLiteral("pluginVersion"), QStringLiteral("1.2.7"));
    o.insert(QStringLiteral("songId"), m_songId);
    if (m_cli.timeScale > 1.0001) o.insert(QStringLiteral("timescale"), m_cli.timeScale);
    const QByteArray bytes = QJsonDocument(o).toJson(QJsonDocument::Indented);
    if (!m_cli.outPath.isEmpty()) {
        QFile f(m_cli.outPath);
        if (f.open(QIODevice::WriteOnly | QIODevice::Truncate)) f.write(bytes);
    }
    qInfo().noquote() << "[selftest]" << QString::fromUtf8(QJsonDocument(o).toJson(QJsonDocument::Compact));
    QTimer::singleShot(120, this, [ok] { QCoreApplication::exit(ok ? 0 : 2); });
}

void MainWindow::toggleFullscreen()
{
    if (isFullScreen()) {
        showNormal();
        setAppBarHeight(m_appBarH);
    } else {
        setAppBarHeight(0);
        showFullScreen();
    }
    if (m_stack->currentWidget() == m_stage) m_stage->setFocus();
}

void MainWindow::captureAndExit(const QString &tag, const QString &path, int delayMs)
{
    QTimer::singleShot(delayMs, this, [this, tag, path] {
        const bool saved = grab().save(path);
        qInfo().noquote() << "[shot]" << tag << path << (saved ? "saved" : "FAILED");
        QCoreApplication::exit(saved ? 0 : 3);
    });
}

void MainWindow::beginCliFlow()
{
    if (m_cli.testMode == QStringLiteral("auto") || m_cli.testMode == QStringLiteral("keys")
        || m_cli.testMode == QStringLiteral("touch")) {
        GameSettings s = m_settings;
        if (m_cli.haveDiff) s.diff = m_cli.diff == QStringLiteral("hard") ? QStringLiteral("hard") : QStringLiteral("standard");
        s.autoPlay = m_cli.testMode == QStringLiteral("auto");
        const double seek = m_cli.haveSeek ? std::max(0.0, m_cli.seek) : 0.0;
        startGame(s, m_cli.testMode, seek);
        return;
    }
    if (m_cli.testMode == QStringLiteral("editor")) {
        // 写谱器存档自检：进编辑器 → 保存 → 走 saved 信号重读落盘谱面，核对键数一致
        showPage(Editor);
        QTimer::singleShot(400, this, [this] {
            const QString before = m_editor->songId();
            const int beforeCount = m_editor->noteCount();
            const QString diff = m_editor->diff();
            m_editor->saveNow();
            const QString after = m_editor->songId();
            const bool ok = !after.isEmpty() && beforeCount > 0 && m_editor->noteCount() == beforeCount;
            QJsonObject o;
            o.insert(QStringLiteral("test"), QStringLiteral("editor"));
            o.insert(QStringLiteral("ok"), ok);
            o.insert(QStringLiteral("song"), after);
            o.insert(QStringLiteral("diff"), diff);
            o.insert(QStringLiteral("notes"), beforeCount);
            o.insert(QStringLiteral("reloaded"), m_editor->noteCount());
            QFile f(m_cli.outPath.isEmpty() ? QStringLiteral("editor_test.json") : m_cli.outPath);
            if (f.open(QIODevice::WriteOnly | QIODevice::Truncate)) f.write(QJsonDocument(o).toJson());
            qInfo().noquote() << "[test] editor" << (ok ? "PASS" : "FAIL") << before << "->" << after << beforeCount;
            QCoreApplication::exit(ok ? 0 : 1);
        });
        return;
    }
    if (m_cli.shot.isEmpty() || m_cli.shotPath.isEmpty()) return;
    const QString path = m_cli.shotPath;
    if (m_cli.shot == QStringLiteral("menu")) {
        showPage(Home);
        QTimer::singleShot(600, this, [this, path] {
            qInfo().noquote() << "[shot] geometry win=" << size() << "home=" << m_home->size() << "dpr=" << devicePixelRatioF();
            const bool saved = grab().save(path);
            qInfo().noquote() << "[shot] menu" << path << (saved ? "saved" : "FAILED");
            QCoreApplication::exit(saved ? 0 : 3);
        });
    } else if (m_cli.shot == QStringLiteral("library") || m_cli.shot == QStringLiteral("leaderboard")
               || m_cli.shot == QStringLiteral("settings") || m_cli.shot == QStringLiteral("sync")
               || m_cli.shot == QStringLiteral("editor")) {
        const int page = m_cli.shot == QStringLiteral("library") ? Library
                         : m_cli.shot == QStringLiteral("leaderboard") ? Ranking
                         : m_cli.shot == QStringLiteral("settings") ? Settings
                         : m_cli.shot == QStringLiteral("sync") ? Sync : Editor;
        showPage(page);
        captureAndExit(m_cli.shot, path, 750);
    } else if (m_cli.shot == QStringLiteral("countdown")) {
        GameSettings s = m_settings;
        s.autoPlay = true;
        startGame(s, QStringLiteral("auto"), 0.0);
        captureAndExit(QStringLiteral("countdown"), path, 1100);
    } else if (m_cli.shot == QStringLiteral("game") || m_cli.shot == QStringLiteral("paused")) {
        GameSettings s = m_settings;
        s.autoPlay = true;
        const double seek = m_cli.haveSeek ? m_cli.seek : 70.0;
        startGame(s, QStringLiteral("auto"), seek);
        QTimer::singleShot(2600, this, [this, path] {
            if (m_cli.shot == QStringLiteral("paused")) {
                m_stage->pauseRun();
                QTimer::singleShot(420, this, [this, path] {
                    const bool saved = grab().save(path);
                    qInfo().noquote() << "[shot] paused" << path << (saved ? "saved" : "FAILED");
                    QCoreApplication::exit(saved ? 0 : 3);
                });
            } else {
                const bool saved = grab().save(path);
                qInfo().noquote() << "[shot] game" << path << (saved ? "saved" : "FAILED");
                QCoreApplication::exit(saved ? 0 : 3);
            }
        });
    } else if (m_cli.shot == QStringLiteral("result")) {
        GameSettings s = m_settings;
        s.autoPlay = true;
        const double seek = m_cli.haveSeek ? m_cli.seek : 111.2;
        // 空 testMode：走正常结算页展示路径（selftest 路径只在 --test=auto 时启用）。
        startGame(s, QString(), seek);
    }
}

void MainWindow::closeEvent(QCloseEvent *event)
{
    saveGameSettings(m_settings);
    ElaWindow::closeEvent(event);
}