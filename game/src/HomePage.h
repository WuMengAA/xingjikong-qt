#pragma once

#include "AppSettings.h"
#include "ChartData.h"

#include <QImage>
#include <QWidget>

class ElaComboBox;
class ElaPushButton;
class ElaSpinBox;
class ElaText;
class ElaToggleSwitch;
class LeaderboardStore;
struct SongEntry;

// 主界面 = 当前曲目的「MISSION CONFIG」：谱面设置 + 开始游戏。
// 曲目由曲库中心（LibraryPage）选中后通过 setSong 切换；设置与设置页共享同一份 GameSettings。
class HomePage : public QWidget
{
    Q_OBJECT
public:
    explicit HomePage(const GameSettings &settings, QWidget *parent = nullptr);

    void setSong(const SongEntry &song, const ChartData &chart);
    void setLeaderboard(const LeaderboardStore *board) { m_board = board; }
    void applySettings(const GameSettings &s);
    GameSettings currentSettings() const;
    void refreshStats();

    const QString &songId() const { return m_songId; }
    const ChartData &chart() const { return m_chart; }

signals:
    void startRequested(const GameSettings &settings);
    void fullscreenRequested();
    void settingsChanged(const GameSettings &settings);

protected:
    void paintEvent(QPaintEvent *event) override;
    void resizeEvent(QResizeEvent *event) override;
    void keyPressEvent(QKeyEvent *event) override;

private:
    ChartData m_chart;
    QString m_songId;
    GameSettings m_settings;
    QImage m_poster;
    const LeaderboardStore *m_board = nullptr;

    ElaText *m_diffLabel = nullptr;
    ElaText *m_speedLabel = nullptr;
    ElaText *m_offsetLabel = nullptr;
    ElaText *m_mvLabel = nullptr;
    ElaText *m_autoLabel = nullptr;
    ElaText *m_modeNote = nullptr;
    ElaText *m_mvNote = nullptr;
    ElaComboBox *m_diffBox = nullptr;
    ElaComboBox *m_speedBox = nullptr;
    ElaSpinBox *m_offsetBox = nullptr;
    ElaToggleSwitch *m_mvSwitch = nullptr;
    ElaToggleSwitch *m_autoSwitch = nullptr;
    ElaPushButton *m_startBtn = nullptr;
    ElaPushButton *m_fullBtn = nullptr;
    ElaText *m_helpTitle = nullptr;
    ElaText *m_helpBody = nullptr;

    void emitChanged();
};