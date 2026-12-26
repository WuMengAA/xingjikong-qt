#pragma once

#include "AppSettings.h"

#include <QJsonObject>
#include <QString>
#include <QVector>

struct ScoreRecord {
    QString songId;
    QString songTitle;
    QString diff;
    QString player;
    QString rank;
    double score = 0.0;
    double accuracy = 100.0;
    int maxCombo = 0;
    int perfect = 0;
    int good = 0;
    int miss = 0;
    int early = 0;
    int late = 0;
    int total = 0;
    qint64 atMs = 0;

    QJsonObject toJson() const;
    static ScoreRecord fromJson(const QJsonObject &o);
};

// 本机排行榜：按 songId+diff 分组、分数降序（并列看准确率/连击/更早达成），每组保留 TOP 50。
// 落盘 %LOCALAPPDATA%/Stelarith/plugins/game/leaderboard.json（--data-dir 可重定向）。
class LeaderboardStore
{
public:
    static constexpr int kKeepPerGroup = 50;

    LeaderboardStore();
    void setFilePath(const QString &path);
    QString filePath() const { return m_path; }

    void load();
    bool save();

    // 写入一条手动游玩记录；返回该记录在本组内的 1 起始名次（超出保留范围返回 -1）。
    int add(const ScoreRecord &r);
    QVector<ScoreRecord> top(const QString &songId, const QString &diff, int limit = kKeepPerGroup) const;
    bool best(const QString &songId, const QString &diff, ScoreRecord *out = nullptr) const;
    int countFor(const QString &songId, const QString &diff) const;
    int totalCount() const { return m_records.size(); }
    qint64 lastPlayAt() const;
    void clearGroup(const QString &songId, const QString &diff);
    void clearAll();
    int pruneAll();

    static ScoreRecord makeRecord(const QString &songId, const QString &songTitle, const PlayResult &r,
                                  const QString &player, qint64 atMs);
    static QString formatTime(qint64 ms); // 本地 "yyyy-MM-dd HH:mm"

private:
    QString m_path;
    QVector<ScoreRecord> m_records;

    static bool better(const ScoreRecord &a, const ScoreRecord &b);
    static QString groupKey(const QString &songId, const QString &diff);
};