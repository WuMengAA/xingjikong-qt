#pragma once

#include "AppSettings.h"
#include "ChartData.h"
#include "ElaWindow.h"
#include "Leaderboard.h"
#include "SongCatalog.h"

#include <QJsonObject>
#include <QString>
#include <QVector>

class QCloseEvent;
class QStackedWidget;
class ChartEditorPage;
class GameStage;
class HomePage;
class LeaderboardPage;
class LibraryPage;
class PluginLink;
class ResultPage;
class SettingsPage;
class SyncPage;
class SyncService;
class ElaPushButton;
class NavBar;

struct CliOptions {
    QString testMode;       // auto | keys | touch
    QString diff;           // standard | hard
    QString outPath;
    QString shot;           // menu | library | leaderboard | settings | sync | game | paused | result | countdown
    QString shotPath;
    double seek = -1.0;
    bool haveSeek = false;
    bool autoPlay = false;
    bool haveDiff = false;
    QString manifestPath;
    QString songId;
    QString dataDir;
    bool record = false;    // 自检用：--test=keys --record 把这一局按手动成绩入榜/入同步队列
    double timeScale = 1.0; // --timescale=N 仅 --test=auto 生效：虚拟时钟 N 倍速快进（不播媒体）
};

class MainWindow : public ElaWindow
{
    Q_OBJECT
public:
    enum Page { Home = 0, Library, Ranking, Settings, Sync, Editor, Stage, Result };

    MainWindow(const GameSettings &settings, const CliOptions &cli, QWidget *parent = nullptr);

protected:
    void closeEvent(QCloseEvent *event) override;

private:
    GameSettings m_settings;
    CliOptions m_cli;
    SongCatalog m_catalog;
    LeaderboardStore m_board;
    ChartData m_chart;
    SongEntry m_current;
    QString m_songId;

    QStackedWidget *m_stack = nullptr;
    NavBar *m_nav = nullptr;
    QVector<ElaPushButton *> m_navBtns;
    HomePage *m_home = nullptr;
    LibraryPage *m_library = nullptr;
    LeaderboardPage *m_boardPage = nullptr;
    SettingsPage *m_settingsPage = nullptr;
    SyncPage *m_syncPage = nullptr;
    ChartEditorPage *m_editor = nullptr;
    GameStage *m_stage = nullptr;
    ResultPage *m_resultPage = nullptr;
    PluginLink *m_link = nullptr;
    SyncService *m_sync = nullptr;
    int m_appBarH = 40;
    bool m_testDone = false;
    Page m_page = Home;

    void buildUi();
    void activateSong(const QString &songId);
    void applySettingsEverywhere(const GameSettings &s);
    void showPage(int page);
    void updateNav();
    void startGame(const GameSettings &s, const QString &testMode = QString(), double seekSec = 0.0);
    void showHome();
    void handleFinished(const PlayResult &r);
    void toggleFullscreen();
    void beginCliFlow();
    void writeTestResult(const PlayResult &r, bool ok, const QString &note);
    QString recordManualScore(const PlayResult &r, int *rank, int *count, bool *newBest);
    QString pageName() const;
    void onImportRequested();
    void onRemoveRequested(const QString &songId);
    void refreshLibrary(const QString &selectId);
    void captureAndExit(const QString &tag, const QString &path, int delayMs = 650);
};