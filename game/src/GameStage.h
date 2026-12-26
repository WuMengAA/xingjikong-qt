#pragma once

#include "AppSettings.h"
#include "ChartData.h"

#include <QElapsedTimer>
#include <QHash>
#include <QImage>
#include <QMediaPlayer>
#include <QTimer>
#include <QVector>
#include <QVideoSink>
#include <QWidget>

class ElaPushButton;
class HitSfx;
class QAudioOutput;
class QEvent;
class QKeyEvent;
class QTouchEvent;

class GameStage : public QWidget
{
    Q_OBJECT
public:
    enum class Mode { Idle, Countdown, Playing, Paused, Finished };

    explicit GameStage(QWidget *parent = nullptr);
    ~GameStage() override;

    void setSong(const ChartData &chart, const QString &mediaPath);
    void applySettings(const GameSettings &s);
    GameSettings settings() const { return m_set; }
    void startRun(bool autoPlay, double seekSec = 0.0, const QString &testMode = QString());
    void pauseRun();
    void resumeRun();
    void retryRun();
    void abortRun();
    void setMvEnabled(bool on);
    void captureShot(const QString &path);
    void setTimeScale(double s);        // 仅自检模式生效：>1 时用虚拟时钟快进（不播媒体）
    double timeScale() const { return m_timeScale; }
    Mode mode() const { return m_mode; }
    double rawTime() const;
    double judgeTime() const;
    PlayResult currentResult() const { return m_result; }
    bool videoOk() const { return m_videoOk && m_videoFrames > 0; }
    QString testMode() const { return m_testMode; }

signals:
    void finished(const PlayResult &result);
    void exitRequested();
    void fullscreenRequested();
    void pauseMenuShown();

protected:
    void paintEvent(QPaintEvent *event) override;
    void resizeEvent(QResizeEvent *event) override;
    void keyPressEvent(QKeyEvent *event) override;
    void keyReleaseEvent(QKeyEvent *event) override;
    void mousePressEvent(QMouseEvent *event) override;
    void mouseReleaseEvent(QMouseEvent *event) override;
    bool event(QEvent *event) override;

private:
    // ---- note runtime ----
    struct NoteState {
        ChartNote base;
        int state = 0;      // 0 pending, 1 holding, 2 done, 3 miss, 4 broken
        int judg = 0;       // 0 none, 1 perfect, 2 good, 3 miss
        int holdSrc = -1;   // 当前按住这条 hold 的输入源 id（任意键/触点都可）
        double weight = 0.0;
        bool embedded = false; // 1.2.6：DRAG 位于同轨某条 HOLD 的按住区间内（需额外点按，不能靠“按住中”自动吃）
    };
    struct FxPop { QString text; double x = 0, y = 0, t = 0, dur = 0.37; QColor col; bool big = false; };
    struct FxBracket { double x = 0, y = 0, t = 0, dur = 0.36, size0 = 22, size1 = 74, lw = 3; QColor col; };
    struct FxParticle { double x = 0, y = 0, vx = 0, vy = 0, g = 200, life = 0, max = 0, size = 2, rot = 0, vr = 0; QColor col; };
    struct FxRing { double x = 0, y = 0, t = 0, dur = 0.46, r0 = 24, r1 = 112, lw = 6; QColor col; };
    struct FxBurst { double x = 0, y = 0, t = 0, dur = 0.28, r0 = 14, r1 = 88; QColor col; };
    struct FxStreak { double x = 0, y = 0, ang = 0, t = 0, dur = 0.26, len = 108, width = 7; QColor col; };

    // ---- core state ----
    ChartData m_chart;
    GameSettings m_set;
    QVector<NoteState> m_notes;
    Mode m_mode = Mode::Idle;
    QString m_testMode;
    PlayResult m_result;
    int m_total = 0, m_judged = 0, m_perfect = 0, m_good = 0, m_miss = 0;
    int m_early = 0, m_late = 0, m_combo = 0, m_maxCombo = 0;
    double m_weight = 0.0, m_score = 0.0;

    // ---- clock / media ----
    QMediaPlayer *m_player = nullptr;
    QAudioOutput *m_audio = nullptr;
    QVideoSink *m_sink = nullptr;
    QImage m_bg;
    bool m_videoOk = false;
    int m_videoFrames = 0;
    bool m_mediaStarted = false;
    bool m_pendingPlay = false;
    double m_lastPosSec = 0.0;
    double m_pausedClock = 0.0;
    double m_countdownTotal = 2.4;
    QElapsedTimer m_posElapsed;
    QElapsedTimer m_countdown;
    QString m_mediaPath;

    // ---- input / fx ----
    bool m_keyDown[4] = {false, false, false, false};  // 物理键位 D/F/J/K 按下态（仅键盘提示用）
    QHash<int, int> m_sourcesDown;       // 输入源 id -> 提示轨（0..3；-1 无轨；-2 暂停按钮触点）
    qint64 m_lastPressMs = -1000000000;
    qint64 m_pendingStartMs = 0;
    QElapsedTimer m_wall;
    double m_laneFlash[4] = {0, 0, 0, 0};
    double m_lanePress[4] = {0, 0, 0, 0};
    double m_laneTap[4] = {0, 0, 0, 0};     // 轨道点击动画（0..1 衰减）
    double m_laneBeam[4] = {0, 0, 0, 0};
    double m_autoHeld[4] = {0, 0, 0, 0};
    double m_flashes = 0.0, m_comboPop = 0.0, m_shake = 0.0;
    double m_timeScale = 1.0;
    QVector<FxPop> m_pops;
    QVector<FxBracket> m_brackets;
    QVector<FxParticle> m_particles;
    QVector<FxRing> m_rings;
    QVector<FxBurst> m_bursts;
    QVector<FxStreak> m_streaks;
    HitSfx *m_sfx = nullptr;
    double m_holdSparkAcc = 0.0;
    double m_holdTickAt[4] = {-1, -1, -1, -1};
    double m_lastPopMs = -1e9;

    // ---- frame timer / bot ----
    QTimer m_tick;
    QTimer m_botTimer;
    QElapsedTimer m_frameElapsed;
    double m_lastDt = 0.016;
    int m_botIdx = 0;
    double m_botReleaseAt[4] = {-1, -1, -1, -1};
    int m_botPresses = 0;

    // ---- view mapping ----
    double m_viewScale = 1.0;
    double m_viewOx = 0.0, m_viewOy = 0.0;
    QRectF m_viewRect;                  // logical 1280x720 mapped rect inside widget

    // ---- pause overlay (Ela widgets) ----
    QWidget *m_pausePanel = nullptr;
    ElaPushButton *m_btnResume = nullptr;
    ElaPushButton *m_btnRestart = nullptr;
    ElaPushButton *m_btnAbort = nullptr;
    ElaPushButton *m_btnFull = nullptr;

    // ---- helpers ----
    void resetRun();
    void setupPausePanel();
    void updatePausePanel();
    void showPausePanel(bool show);
    void tick();
    void updatePlaying(double dt);
    void updateFx(double dt);
    void finishGame();
    void pressSource(int src, int hintLane);
    void releaseSource(int src);
    bool anySourceDown() const { return !m_sourcesDown.isEmpty(); }
    void applyHit(int idx, int judg, double diff, bool autoHit);
    void applyMiss(int idx);
    void breakHold(int idx);
    void spawnJudgeFx(const NoteState &n, int judg, const QColor &col);
    void spawnHoldEndFx(int lane, double timeAt);
    void lanePoseAt(double t, int lane, double &x, double &y, double &rot, double &speed) const;
    void lanePointAt(double t, int lane, double &x, double &y, double &rot) const;
    bool laneNotePos(const ChartNote &n, double jt, double &x, double &y) const;
    void updateHoldFx(double jt, double realDt);
    void judgeTick(double jt);
    void autoTick(double jt);
    void botTick();
    void handleTouchEvent(QTouchEvent *event);
    int laneHintAt(const QPointF &lp) const;
    QPointF logicalPos(const QPointF &widgetPos) const;
    bool inPauseButton(const QPointF &lp) const;
    bool inPlayfieldButton(const QPointF &lp) const;
    void markPreSeeked(double seekSec);
    double baseSpeed() const { return 318.0; }

    // ---- painting (GameStagePaint.cpp) ----
    void paintStage(QPainter &p, double jt, double raw);
    void drawBackground(QPainter &p, double t, double energy, const QString &glow);
    void drawFallback(QPainter &p, double t, double energy, const QString &glow);
    void drawPlayfield(QPainter &p, double jt);
    void drawSpeedSides(QPainter &p, double jt);   // 屏幕两侧速度条：加速/减速可见
    void drawNote(QPainter &p, const NoteState &n, double jt, double poseX, double poseY, double rot,
                  double lineSpeed, double look);
    void drawTapShape(QPainter &p, double x, double y, double rot, const QColor &col, double scale, double alpha);
    void drawFlickShape(QPainter &p, double x, double y, double rot, double scale, double alpha);
    void drawDragShape(QPainter &p, double x, double y, double rot, double scale, double alpha);
    void drawHitFx(QPainter &p, double x, double y, double size, double alpha, const QColor &col, double lw);
    void drawHud(QPainter &p, double jt);
    void drawCountdown(QPainter &p, double raw);
    void drawPausedDim(QPainter &p);
};