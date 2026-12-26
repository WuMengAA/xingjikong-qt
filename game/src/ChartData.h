#pragma once

#include <QString>
#include <QVector>

struct ChartNote {
    double t = 0.0;
    int lane = 0;
    QString type = QStringLiteral("tap");
    double dur = 0.0;
    int id = 0;
};

struct LineKey {
    double t = 0.0;
    double x = 640.0;
    double y = 520.0;
    double rotDeg = 0.0;
    double speed = 1.0;
};

struct ChartSection {
    double start = 0.0;
    QString name;
};

// Chart data parsed from assets/chart.json (same 16th-grid chart as the web stage).
struct ChartData {
    QString title;
    QString subtitle;
    double bpm = 174.0;
    double duration = 113.78;
    double beat = 0.344828;
    double phase = 0.0;    // 第 1 小节第 1 拍的起始秒（写谱器 / 试玩对齐用）
    QVector<ChartSection> sections;
    QVector<ChartNote> hardNotes;
    QVector<ChartNote> standardNotes;
    QVector<LineKey> lineKeys;              // 公共基准位姿关键帧（[t,x,y,rot,speed]）
    QVector<QVector<LineKey>> laneKeys;     // 可选 4 轨独立判定线关键帧；缺省按 lineKeys + 轨道间距派生

    bool load(const QString &path, QString *err = nullptr);
    const QVector<ChartNote> &notesFor(const QString &diff) const;
    void poseAt(double t, double &x, double &y, double &rotDeg, double &speed) const;
    // 单个键位的判定线位姿：有 laneKeys[i] 用自身关键帧，否则由公共 lineKeys 沿判定线法向偏移得到。
    void poseAtLane(double t, int lane, double &x, double &y, double &rotDeg, double &speed) const;
    static double laneOffset(int lane);
    QString sectionName(double t) const;
    double sectionEnergy(double t) const;
};