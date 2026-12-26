#include "SyncService.h"

#include "GameData.h"
#include "PluginLink.h"

#include <QDateTime>
#include <QFile>
#include <QJsonDocument>
#include <cmath>

namespace {
constexpr int kMaxHistory = 60;

QString diffLabel(const QString &d)
{
    return d == QStringLiteral("hard") ? QStringLiteral("HARD") : QStringLiteral("STANDARD");
}

QString fmtScore(double v)
{
    const long long n = static_cast<long long>(std::floor(v + 0.5));
    QString d = QString::number(n);
    for (int i = d.size() - 3; i > 0; i -= 3) d.insert(i, QLatin1Char(','));
    return d;
}
} // namespace

SyncService::SyncService(PluginLink *link, QObject *parent) : QObject(parent), m_link(link)
{
    load();
    if (m_link) {
        connect(m_link, &PluginLink::welcomeChanged, this, [this](bool ok) {
            if (ok) flush();
            emit changed();
        });
    }
}

QString SyncService::path() const
{
    return GameData::file(QStringLiteral("sync.json"));
}

bool SyncService::hostConnected() const
{
    return m_link && m_link->isWelcomed();
}

bool SyncService::isPluginLaunched() const
{
    return m_link && m_link->isPluginLaunched();
}

void SyncService::setEnabled(bool on)
{
    if (m_enabled == on) return;
    m_enabled = on;
    emit changed();
    if (on) flush();
}

void SyncService::reload()
{
    load();
    emit changed();
}

void SyncService::load()
{
    m_pending.clear();
    m_history.clear();
    m_lastSyncAt = 0;
    QFile f(path());
    if (!f.open(QIODevice::ReadOnly)) return;
    const QJsonObject root = QJsonDocument::fromJson(f.readAll()).object();
    for (const QJsonValue &v : root.value(QStringLiteral("pending")).toArray())
        m_pending.append(ScoreRecord::fromJson(v.toObject()));
    for (const QJsonValue &v : root.value(QStringLiteral("history")).toArray()) {
        const QJsonObject o = v.toObject();
        SyncEvent e;
        e.atMs = static_cast<qint64>(o.value(QStringLiteral("atMs")).toDouble());
        e.kind = o.value(QStringLiteral("kind")).toString();
        e.title = o.value(QStringLiteral("title")).toString();
        e.content = o.value(QStringLiteral("content")).toString();
        e.delivered = o.value(QStringLiteral("delivered")).toBool();
        e.detail = o.value(QStringLiteral("detail")).toString();
        m_history.append(e);
    }
    m_lastSyncAt = static_cast<qint64>(root.value(QStringLiteral("lastSyncAtMs")).toDouble());
}

void SyncService::save()
{
    QJsonArray pend;
    for (const ScoreRecord &r : m_pending) pend.append(r.toJson());
    QJsonArray hist;
    for (const SyncEvent &e : m_history) {
        hist.append(QJsonObject{
            {QStringLiteral("atMs"), static_cast<double>(e.atMs)}, {QStringLiteral("kind"), e.kind},
            {QStringLiteral("title"), e.title}, {QStringLiteral("content"), e.content},
            {QStringLiteral("delivered"), e.delivered}, {QStringLiteral("detail"), e.detail},
        });
    }
    QJsonObject root{
        {QStringLiteral("version"), 1},
        {QStringLiteral("lastSyncAtMs"), static_cast<double>(m_lastSyncAt)},
        {QStringLiteral("pending"), pend},
        {QStringLiteral("history"), hist},
    };
    QFile f(path());
    if (f.open(QIODevice::WriteOnly | QIODevice::Truncate))
        f.write(QJsonDocument(root).toJson(QJsonDocument::Indented));
}

QString SyncService::scoreTitle(const ScoreRecord &r)
{
    return QStringLiteral("音游成绩 · %1").arg(r.songTitle.isEmpty() ? r.songId : r.songTitle);
}

QString SyncService::scoreContent(const ScoreRecord &r)
{
    return QStringLiteral("%1 · %2 · %3 · %4 · %5P/%6G/%7M")
        .arg(r.player, diffLabel(r.diff), fmtScore(r.score), r.rank)
        .arg(r.perfect)
        .arg(r.good)
        .arg(r.miss);
}

QJsonObject SyncService::notifyParamsFor(const QString &title, const QString &content, const QString &detail)
{
    QJsonObject flags{{QStringLiteral("severity"), QStringLiteral("inform")}};
    if (!detail.isEmpty()) flags.insert(QStringLiteral("detail"), detail);
    return QJsonObject{
        {QStringLiteral("kind"), QStringLiteral("island")},
        {QStringLiteral("title"), title},
        {QStringLiteral("content"), content},
        {QStringLiteral("from"), QStringLiteral("game")},
        {QStringLiteral("seconds"), 5},
        {QStringLiteral("flags"), flags},
    };
}

void SyncService::enqueueScore(const ScoreRecord &r)
{
    m_pending.append(r);
    if (m_pending.size() > 100) m_pending.remove(0, m_pending.size() - 100);
    save();
    emit changed();
    flush();
}

void SyncService::enqueueTest(const QString &player)
{
    ScoreRecord r;
    r.songId = QStringLiteral("_test");
    r.songTitle = QStringLiteral("星集控联动测试");
    r.diff = QStringLiteral("standard");
    r.player = cleanPlayerName(player);
    r.rank = QStringLiteral("S");
    r.score = 993448;
    r.perfect = 627;
    r.good = 14;
    r.miss = 0;
    r.total = 641;
    r.atMs = QDateTime::currentMSecsSinceEpoch();
    m_pending.append(r);
    save();
    emit changed();
    flush();
}

int SyncService::flush()
{
    if (!m_enabled || !hostConnected() || m_pending.isEmpty()) return 0;
    int sent = 0;
    QVector<ScoreRecord> remain;
    for (const ScoreRecord &r : m_pending) {
        const bool isTest = r.songId == QStringLiteral("_test");
        const QString title = isTest ? QStringLiteral("星集控联动 · 音游通道正常") : scoreTitle(r);
        const QString content = isTest
            ? QStringLiteral("%1 的测试成绩：%2 · S · 1,000,000 满分线").arg(r.player).arg(fmtScore(r.score))
            : scoreContent(r) + QStringLiteral(" · 连击 %1").arg(r.maxCombo);
        const bool ok = m_link->sendNotify(notifyParamsFor(title, content, QStringLiteral("game")));
        if (!ok) {
            remain.append(r);
            continue;
        }
        SyncEvent e;
        e.atMs = QDateTime::currentMSecsSinceEpoch();
        e.kind = isTest ? QStringLiteral("test") : QStringLiteral("score");
        e.title = title;
        e.content = content;
        e.delivered = true;
        e.detail = QStringLiteral("宿主通道 → 灵动岛");
        m_history.prepend(e);
        m_lastSyncAt = e.atMs;
        ++sent;
        emit pushed(e);
    }
    m_pending = remain;
    while (m_history.size() > kMaxHistory) m_history.removeLast();
    save();
    emit changed();
    return sent;
}

void SyncService::clearHistory()
{
    m_history.clear();
    emit changed();
}

QJsonObject SyncService::statusJson(const QString &channelLabel) const
{
    QJsonObject o{
        {QStringLiteral("connected"), hostConnected()},
        {QStringLiteral("launchedByHost"), isPluginLaunched()},
        {QStringLiteral("enabled"), m_enabled},
        {QStringLiteral("pending"), m_pending.size()},
        {QStringLiteral("lastSyncAtMs"), static_cast<double>(m_lastSyncAt)},
        {QStringLiteral("historyCount"), m_history.size()},
    };
    if (!channelLabel.isEmpty()) o.insert(QStringLiteral("channel"), channelLabel);
    if (m_link) o.insert(QStringLiteral("port"), m_link->port());
    return o;
}