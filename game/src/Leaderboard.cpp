#include "Leaderboard.h"

#include "GameData.h"

#include <QDateTime>
#include <QFile>
#include <QHash>
#include <QJsonArray>
#include <QJsonDocument>
#include <algorithm>

QJsonObject ScoreRecord::toJson() const
{
    return QJsonObject{
        {QStringLiteral("songId"), songId}, {QStringLiteral("songTitle"), songTitle},
        {QStringLiteral("diff"), diff}, {QStringLiteral("player"), player},
        {QStringLiteral("rank"), rank}, {QStringLiteral("score"), score},
        {QStringLiteral("accuracy"), accuracy}, {QStringLiteral("maxCombo"), maxCombo},
        {QStringLiteral("perfect"), perfect}, {QStringLiteral("good"), good},
        {QStringLiteral("miss"), miss}, {QStringLiteral("early"), early},
        {QStringLiteral("late"), late}, {QStringLiteral("total"), total},
        {QStringLiteral("atMs"), static_cast<double>(atMs)},
    };
}

ScoreRecord ScoreRecord::fromJson(const QJsonObject &o)
{
    ScoreRecord r;
    r.songId = o.value(QStringLiteral("songId")).toString();
    r.songTitle = o.value(QStringLiteral("songTitle")).toString();
    r.diff = o.value(QStringLiteral("diff")).toString(QStringLiteral("standard"));
    r.player = o.value(QStringLiteral("player")).toString(QStringLiteral("PLAYER"));
    r.rank = o.value(QStringLiteral("rank")).toString();
    r.score = o.value(QStringLiteral("score")).toDouble();
    r.accuracy = o.value(QStringLiteral("accuracy")).toDouble();
    r.maxCombo = o.value(QStringLiteral("maxCombo")).toInt();
    r.perfect = o.value(QStringLiteral("perfect")).toInt();
    r.good = o.value(QStringLiteral("good")).toInt();
    r.miss = o.value(QStringLiteral("miss")).toInt();
    r.early = o.value(QStringLiteral("early")).toInt();
    r.late = o.value(QStringLiteral("late")).toInt();
    r.total = o.value(QStringLiteral("total")).toInt();
    r.atMs = static_cast<qint64>(o.value(QStringLiteral("atMs")).toDouble());
    return r;
}

LeaderboardStore::LeaderboardStore() : m_path(GameData::file(QStringLiteral("leaderboard.json"))) {}

void LeaderboardStore::setFilePath(const QString &path)
{
    m_path = path;
    load();
}

QString LeaderboardStore::groupKey(const QString &songId, const QString &diff)
{
    return songId + QLatin1Char('|') + diff;
}

bool LeaderboardStore::better(const ScoreRecord &a, const ScoreRecord &b)
{
    if (std::abs(a.score - b.score) > 1e-6) return a.score > b.score;
    if (std::abs(a.accuracy - b.accuracy) > 1e-6) return a.accuracy > b.accuracy;
    if (a.maxCombo != b.maxCombo) return a.maxCombo > b.maxCombo;
    return a.atMs < b.atMs; // 同分先到者在前
}

void LeaderboardStore::load()
{
    m_records.clear();
    QFile f(m_path);
    if (!f.open(QIODevice::ReadOnly)) return;
    const QJsonDocument doc = QJsonDocument::fromJson(f.readAll());
    const QJsonArray arr = doc.object().value(QStringLiteral("records")).toArray();
    for (const QJsonValue &v : arr) m_records.append(ScoreRecord::fromJson(v.toObject()));
    pruneAll();
}

bool LeaderboardStore::save()
{
    pruneAll();
    QJsonArray arr;
    for (const ScoreRecord &r : m_records) arr.append(r.toJson());
    QJsonObject root;
    root.insert(QStringLiteral("version"), 1);
    root.insert(QStringLiteral("records"), arr);
    QFile f(m_path);
    if (!f.open(QIODevice::WriteOnly | QIODevice::Truncate)) return false;
    f.write(QJsonDocument(root).toJson(QJsonDocument::Indented));
    return true;
}

int LeaderboardStore::pruneAll()
{
    QHash<QString, QVector<ScoreRecord>> groups;
    for (const ScoreRecord &r : m_records) groups[groupKey(r.songId, r.diff)].append(r);
    QVector<ScoreRecord> kept;
    const QStringList keys = groups.keys();
    for (const QString &k : keys) {
        QVector<ScoreRecord> &g = groups[k];
        std::stable_sort(g.begin(), g.end(), better);
        if (g.size() > kKeepPerGroup) g.resize(kKeepPerGroup);
        kept += g;
    }
    const int removed = m_records.size() - kept.size();
    m_records = kept;
    return removed;
}

int LeaderboardStore::add(const ScoreRecord &r)
{
    const QString key = groupKey(r.songId, r.diff);
    QVector<ScoreRecord> group;
    for (const ScoreRecord &x : m_records) {
        if (groupKey(x.songId, x.diff) == key) group.append(x);
    }
    group.append(r);
    std::stable_sort(group.begin(), group.end(), better);
    int rankIdx = -1;
    for (int i = 0; i < group.size(); ++i) {
        if (group[i].atMs == r.atMs && std::abs(group[i].score - r.score) < 1e-9 && group[i].player == r.player) {
            rankIdx = i;
            break;
        }
    }
    // 重建 m_records：保留其他组 + 本组截断后结果
    QVector<ScoreRecord> next;
    next.reserve(m_records.size() + 1);
    for (const ScoreRecord &x : m_records) {
        if (groupKey(x.songId, x.diff) != key) next.append(x);
    }
    const int kept = std::min(static_cast<int>(group.size()), kKeepPerGroup);
    for (int i = 0; i < kept; ++i) next.append(group[i]);
    m_records = next;
    save();
    if (rankIdx < 0 || rankIdx >= kept) return -1;
    return rankIdx + 1;
}

QVector<ScoreRecord> LeaderboardStore::top(const QString &songId, const QString &diff, int limit) const
{
    const QString key = groupKey(songId, diff);
    QVector<ScoreRecord> out;
    for (const ScoreRecord &r : m_records) {
        if (groupKey(r.songId, r.diff) == key) out.append(r);
    }
    std::stable_sort(out.begin(), out.end(), better);
    if (out.size() > limit) out.resize(limit);
    return out;
}

bool LeaderboardStore::best(const QString &songId, const QString &diff, ScoreRecord *out) const
{
    const QVector<ScoreRecord> t = top(songId, diff, 1);
    if (t.isEmpty()) return false;
    if (out) *out = t.first();
    return true;
}

int LeaderboardStore::countFor(const QString &songId, const QString &diff) const
{
    const QString key = groupKey(songId, diff);
    int n = 0;
    for (const ScoreRecord &r : m_records) {
        if (groupKey(r.songId, r.diff) == key) ++n;
    }
    return n;
}

qint64 LeaderboardStore::lastPlayAt() const
{
    qint64 m = 0;
    for (const ScoreRecord &r : m_records) m = std::max(m, r.atMs);
    return m;
}

void LeaderboardStore::clearGroup(const QString &songId, const QString &diff)
{
    const QString key = groupKey(songId, diff);
    m_records.erase(std::remove_if(m_records.begin(), m_records.end(),
                                   [&](const ScoreRecord &r) { return groupKey(r.songId, r.diff) == key; }),
                    m_records.end());
    save();
}

void LeaderboardStore::clearAll()
{
    m_records.clear();
    save();
}

ScoreRecord LeaderboardStore::makeRecord(const QString &songId, const QString &songTitle, const PlayResult &r,
                                         const QString &player, qint64 atMs)
{
    ScoreRecord s;
    s.songId = songId;
    s.songTitle = songTitle;
    s.diff = r.diff;
    s.player = cleanPlayerName(player);
    s.rank = r.rank;
    s.score = r.score;
    s.accuracy = r.accuracy;
    s.maxCombo = r.maxCombo;
    s.perfect = r.perfect;
    s.good = r.good;
    s.miss = r.miss;
    s.early = r.early;
    s.late = r.late;
    s.total = r.total;
    s.atMs = atMs;
    return s;
}

QString LeaderboardStore::formatTime(qint64 ms)
{
    if (ms <= 0) return QStringLiteral("—");
    return QDateTime::fromMSecsSinceEpoch(ms).toString(QStringLiteral("yyyy-MM-dd HH:mm"));
}