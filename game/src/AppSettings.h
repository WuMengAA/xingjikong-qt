#pragma once

#include <QJsonObject>
#include <QSettings>
#include <QString>

struct GameSettings {
    QString diff = QStringLiteral("standard");
    double speed = 1.0;
    int offsetMs = 0;
    bool autoPlay = false;
    bool mv = true;
    int volume = 80;                              // 0..100
    QString playerName = QStringLiteral("PLAYER"); // 排行榜显示名
    bool syncEnabled = true;                      // 同步星集控（宿主通道）
    double laneDx[4] = {0.0, 0.0, 0.0, 0.0};      // 每轨判定线独立位置微调（逻辑像素）
    double laneDy[4] = {0.0, 0.0, 0.0, 0.0};
};

struct PlayResult {
    QString diff;
    QString mode;
    int total = 0;
    int judged = 0;
    int perfect = 0;
    int good = 0;
    int miss = 0;
    int early = 0;
    int late = 0;
    int maxCombo = 0;
    double score = 0.0;
    double accuracy = 100.0;
    QString rank;
    bool videoOk = false;
    double maxVideoDiff = 0.0;
    double duration = 0.0;

    QJsonObject toJson() const
    {
        return QJsonObject{
            {QStringLiteral("diff"), diff}, {QStringLiteral("mode"), mode},
            {QStringLiteral("total"), total}, {QStringLiteral("judged"), judged},
            {QStringLiteral("perfect"), perfect}, {QStringLiteral("good"), good},
            {QStringLiteral("miss"), miss}, {QStringLiteral("early"), early},
            {QStringLiteral("late"), late}, {QStringLiteral("maxCombo"), maxCombo},
            {QStringLiteral("score"), score}, {QStringLiteral("accuracy"), accuracy},
            {QStringLiteral("rank"), rank}, {QStringLiteral("videoOk"), videoOk},
            {QStringLiteral("maxVideoDiff"), maxVideoDiff}, {QStringLiteral("duration"), duration},
        };
    }
};

inline QString cleanPlayerName(const QString &raw)
{
    QString n = raw.trimmed();
    if (n.size() > 16) n = n.left(16);
    if (n.isEmpty()) n = QStringLiteral("PLAYER");
    return n;
}

inline void loadGameSettings(GameSettings &s)
{
    QSettings st(QStringLiteral("Stelarith"), QStringLiteral("EndfieldRhythmPlugin"));
    s.diff = st.value(QStringLiteral("diff"), s.diff).toString();
    if (s.diff != QStringLiteral("hard")) s.diff = QStringLiteral("standard");
    s.speed = st.value(QStringLiteral("speed"), s.speed).toDouble();
    if (s.speed < 0.5 || s.speed > 2.0) s.speed = 1.0;
    s.offsetMs = st.value(QStringLiteral("offsetMs"), s.offsetMs).toInt();
    s.offsetMs = qBound(-300, s.offsetMs, 300);
    s.autoPlay = st.value(QStringLiteral("autoPlay"), s.autoPlay).toBool();
    s.mv = st.value(QStringLiteral("mv"), s.mv).toBool();
    s.volume = qBound(0, st.value(QStringLiteral("volume"), s.volume).toInt(), 100);
    s.playerName = cleanPlayerName(st.value(QStringLiteral("playerName"), s.playerName).toString());
    s.syncEnabled = st.value(QStringLiteral("syncEnabled"), s.syncEnabled).toBool();
    for (int i = 0; i < 4; ++i) {
        s.laneDx[i] = qBound(-260.0, st.value(QStringLiteral("laneDx%1").arg(i), s.laneDx[i]).toDouble(), 260.0);
        s.laneDy[i] = qBound(-260.0, st.value(QStringLiteral("laneDy%1").arg(i), s.laneDy[i]).toDouble(), 260.0);
    }
}

inline void saveGameSettings(const GameSettings &s)
{
    QSettings st(QStringLiteral("Stelarith"), QStringLiteral("EndfieldRhythmPlugin"));
    st.setValue(QStringLiteral("diff"), s.diff);
    st.setValue(QStringLiteral("speed"), s.speed);
    st.setValue(QStringLiteral("offsetMs"), s.offsetMs);
    st.setValue(QStringLiteral("autoPlay"), s.autoPlay);
    st.setValue(QStringLiteral("mv"), s.mv);
    st.setValue(QStringLiteral("volume"), s.volume);
    st.setValue(QStringLiteral("playerName"), s.playerName);
    st.setValue(QStringLiteral("syncEnabled"), s.syncEnabled);
    for (int i = 0; i < 4; ++i) {
        st.setValue(QStringLiteral("laneDx%1").arg(i), s.laneDx[i]);
        st.setValue(QStringLiteral("laneDy%1").arg(i), s.laneDy[i]);
    }
}