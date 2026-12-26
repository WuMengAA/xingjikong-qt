#pragma once

#include "AppSettings.h"
#include "ChartData.h"

#include <QElapsedTimer>
#include <QTimer>
#include <QWidget>

class ElaPushButton;
struct SongEntry;

class ResultPage : public QWidget
{
    Q_OBJECT
public:
    explicit ResultPage(QWidget *parent = nullptr);

    void setSong(const SongEntry &song, const ChartData &chart);
    void setResult(const PlayResult &r, const GameSettings &s, int boardRank = 0, int boardCount = 0,
                   bool newBest = false, const QString &syncNote = QString());
    void captureAfterShown();

signals:
    void retryRequested();
    void backRequested();

protected:
    void paintEvent(QPaintEvent *event) override;
    void resizeEvent(QResizeEvent *event) override;
    void keyPressEvent(QKeyEvent *event) override;

private:
    ChartData m_chart;
    QString m_songId;
    PlayResult m_result;
    GameSettings m_settings;
    int m_boardRank = 0;
    int m_boardCount = 0;
    bool m_newBest = false;
    QString m_syncNote;
    QTimer m_anim;
    QElapsedTimer m_clock;
    ElaPushButton *m_retryBtn = nullptr;
    ElaPushButton *m_backBtn = nullptr;
};