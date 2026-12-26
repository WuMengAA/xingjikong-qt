#pragma once

#include "Leaderboard.h"

#include <QJsonArray>
#include <QJsonObject>
#include <QObject>
#include <QString>
#include <QVector>

class PluginLink;

struct SyncEvent {
    qint64 atMs = 0;
    QString kind;      // "score" | "test"
    QString title;
    QString content;
    bool delivered = false;
    QString detail;    // 失败原因 / 通道说明
};

// 「同步星集控」：成绩摘要经被控端插件宿主通道（PluginLink → notify / 灵动岛）推送。
// 宿主不在线（单独运行 / 未握手）时成绩不丢：进 sync.json 的 pending 队列，握手成功后自动补推。
class SyncService : public QObject
{
    Q_OBJECT
public:
    explicit SyncService(PluginLink *link, QObject *parent = nullptr);

    void setEnabled(bool on);
    bool enabled() const { return m_enabled; }
    bool hostConnected() const;
    bool isPluginLaunched() const;

    void enqueueScore(const ScoreRecord &r);
    // 推一条测试通知（同步页「测试推送」按钮）：同样走队列，离线时排队。
    void enqueueTest(const QString &player);
    // 尝试把队列里的条目推给宿主；返回本次成功推送条数。未连接/未启用时不动队列。
    int flush();
    void reload();
    void clearHistory();

    int pendingCount() const { return m_pending.size(); }
    const QVector<ScoreRecord> &pending() const { return m_pending; }
    const QVector<SyncEvent> &history() const { return m_history; }
    qint64 lastSyncAt() const { return m_lastSyncAt; }
    QJsonObject statusJson(const QString &channelLabel = QString()) const;

    static QJsonObject notifyParamsFor(const QString &title, const QString &content, const QString &detail = QString());

signals:
    void changed();
    void pushed(const SyncEvent &ev);

private:
    PluginLink *m_link = nullptr;
    bool m_enabled = true;
    QVector<ScoreRecord> m_pending;
    QVector<SyncEvent> m_history;
    qint64 m_lastSyncAt = 0;
    bool m_savedOnce = false;

    QString path() const;
    void load();
    void save();
    static QString scoreTitle(const ScoreRecord &r);
    static QString scoreContent(const ScoreRecord &r);
};