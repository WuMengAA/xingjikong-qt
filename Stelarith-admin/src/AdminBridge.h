#pragma once

#include <QObject>
#include <QString>
#include <QVariantMap>
#include <QVariantList>
#include <QUrl>
#include <QJsonObject>
#include <QSet>

// Qt 6.12 的 constexpr moc 把本 target 的所有 moc_*.cpp 合进同一个
// mocs_compilation.cpp 翻译单元，且按源文件顺序：moc_AdminBridge.cpp 排第一。
// Q_PROPERTY(DeviceModel*) / (EventLogModel*) 会实例化
// is_complete<DeviceModel, void>；若此处只前向声明，该 TU 里首次实例化就是
// false 并被缓存，后面 moc_DeviceModel.cpp 即便含完整头也仍报
// "'Meta Types must be fully defined'"（qmetatype.h:381）。
// ⇒ 这里必须给完整定义（AGENTS.md §10.4 允许「模板实例化需要」的例外）。
// 本工程仅 3 个 Q_OBJECT 头，前向声明省不到重编译时间。
#include "DeviceModel.h"
#include "EventLogModel.h"

class QWebSocket;
class QNetworkAccessManager;
class QNetworkReply;

// 新后端 /ws/admin 桥（AGENTS.md §10.9：QML 只画图，网络/JSON 全在 C++）。
//
// 协议逐字对齐 Stelarith-admin-server/src/{protocol/codec.js,gateway/auth.js,router/index.js}：
//   · 首条必须 v1 信封 auth：{v:1,type:"auth",id:"",ts,payload:{token}} —— 服务端据此设
//     ws.__v1=true，后续**全部**回 v1 信封；发扁平会回落成扁平（更难解析，但不破链）。
//   · 成功推 admin-ready {viewers} + devices {devices,at}。
//   · 可发：subscribe{uid} / unsubscribe{uid} / instruction{uid?,schoolId,classId,action,params}
//           / devices（重拉）。回：subscribed / instruction-ack / error / devices。
//   · 广播：devices-changed{uid,online}、device-offline{uid,reason}；上行原样转发
//     event/receipt/heartbeat/... 给订阅者。
//   · 后端设备表**不带在线态** ⇒ 另用 GET /health 的 gateway.agentList 取在线集合，
//     并用 devices-changed 做增量，二者合并进 DeviceModel。
//
// 术语：本工程统一「管理端 / 被控端」（用户 m07138 裁决），不用旧 viewer 的"教室机"等词。
class AdminBridge : public QObject
{
    Q_OBJECT
    Q_PROPERTY(bool connected READ connected NOTIFY connectedChanged)
    Q_PROPERTY(QString statusText READ statusText NOTIFY statusTextChanged)
    Q_PROPERTY(QString selectedUid READ selectedUid WRITE setSelectedUid NOTIFY selectedUidChanged)
    Q_PROPERTY(QString adminToken READ adminToken WRITE setAdminToken NOTIFY adminTokenChanged)
    Q_PROPERTY(QString serverUrl READ serverUrl WRITE setServerUrl NOTIFY serverUrlChanged)
    Q_PROPERTY(DeviceModel *devices READ devices CONSTANT)
    Q_PROPERTY(EventLogModel *logs READ logs CONSTANT)
    Q_PROPERTY(int onlineCount READ onlineCount NOTIFY onlineCountChanged)
    Q_PROPERTY(int deviceCount READ deviceCount NOTIFY deviceCountChanged)
    Q_PROPERTY(QString lastError READ lastError NOTIFY lastErrorChanged)
    // 更新日志（用户 m08463 第 1 项）：数据源 GET /api/public/changelog，
    // 与现役 8788 /api/public/ota 同一份 Stelarith-cloud/ota-*.json（两端同源）。
    // QML 只绑这几个扁平 QString / QVariantList，不解析原始 JSON（§10.9）。
    Q_PROPERTY(QString changelogVersion READ changelogVersion NOTIFY changelogChanged)
    Q_PROPERTY(QString changelogNotes READ changelogNotes NOTIFY changelogChanged)
    Q_PROPERTY(QString changelogPublishedAt READ changelogPublishedAt NOTIFY changelogChanged)
    Q_PROPERTY(int changelogCount READ changelogCount NOTIFY changelogChanged)
    Q_PROPERTY(QVariantList changelogHistory READ changelogHistory NOTIFY changelogChanged)

public:
    explicit AdminBridge(QObject *parent = nullptr);
    ~AdminBridge() override;

    bool connected() const;
    QString statusText() const;
    QString selectedUid() const;
    QString adminToken() const;
    QString serverUrl() const;
    DeviceModel *devices() const;
    EventLogModel *logs() const;
    int onlineCount() const;
    int deviceCount() const;
    QString lastError() const;
    QString changelogVersion() const;
    QString changelogNotes() const;
    QString changelogPublishedAt() const;
    int changelogCount() const;
    QVariantList changelogHistory() const;

    void setSelectedUid(const QString &uid);
    void setAdminToken(const QString &t);
    void setServerUrl(const QString &u);

public slots:
    Q_INVOKABLE void connectToServer();
    Q_INVOKABLE void disconnectFromServer();
    Q_INVOKABLE void refreshDevices();
    Q_INVOKABLE void refreshHealth();
    Q_INVOKABLE void refreshChangelog();
    // 定向指令：uid 为空则按 (schoolId,classId) 批量；params 是 QVariantMap（QML 只传字面量）。
    Q_INVOKABLE QString sendInstruction(const QString &action,
                                        const QVariantMap &params,
                                        const QString &uid,
                                        const QString &schoolId,
                                        const QString &classId);
    Q_INVOKABLE void selectDevice(const QString &uid);
    Q_INVOKABLE void pollOnce();

signals:
    void connectedChanged();
    void statusTextChanged();
    void selectedUidChanged();
    void adminTokenChanged();
    void serverUrlChanged();
    void onlineCountChanged();
    void deviceCountChanged();
    void lastErrorChanged();
    void devicesReceived(int count);
    void instructionAck(const QString &id, int sent);
    void uplink(const QString &type, const QVariantMap &payload, const QString &uid);
    void changelogChanged();

private:
    void onConnected();
    void onDisconnected();
    void onTextMessage(const QString &msg);
    void onBinaryMessage(const QByteArray &data);
    void onSocketError();
    void onHealthReply(QNetworkReply *reply);
    void parseChangelogReply(const QJsonObject &root);

    void sendEnvelope(const QString &type, const QJsonObject &payload, const QString &id = QString());
    void handleMessage(const QString &type, const QJsonObject &payload, const QString &id);
    void setConnected(bool on);
    void setStatus(const QString &s);
    void setLastError(const QString &s);
    void applyOnlineFromHealth(const QJsonObject &root);
    void log(const QString &level, const QString &source, const QString &text);

    QWebSocket *m_socket = nullptr;
    QNetworkAccessManager *m_nam = nullptr;
    DeviceModel *m_devices = nullptr;
    EventLogModel *m_logs = nullptr;

    bool m_connected = false;
    QString m_status = QStringLiteral("未连接");
    QString m_selectedUid;
    QString m_adminToken;
    QString m_serverUrl = QStringLiteral("ws://127.0.0.1:8855/ws/admin");
    QString m_healthUrl = QStringLiteral("http://127.0.0.1:8855/health");
    QString m_changelogUrl = QStringLiteral("http://127.0.0.1:8855/api/public/changelog");
    QString m_lastError;
    QString m_changelogVersion;
    QString m_changelogNotes;
    QString m_changelogPublishedAt;
    QVariantList m_changelogHistory;
    QSet<QString> m_onlineUids;
    quint64 m_msgSeq = 0;
};
