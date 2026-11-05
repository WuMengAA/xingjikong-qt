#include "AdminBridge.h"
#include "DeviceModel.h"
#include "EventLogModel.h"

#include <QWebSocket>
#include <QNetworkAccessManager>
#include <QNetworkRequest>
#include <QNetworkReply>
#include <QJsonDocument>
#include <QJsonArray>
#include <QJsonValue>
#include <QUrlQuery>
#include <QTimer>
#include <QDateTime>

// v1 信封：{v:1,type,id,ts,payload}。与 admin-server/src/protocol/codec.js::wrapOutgoing(peerV1=true)
// 逐字一致 —— 服务端靠「首条非 legacy」把 ws.__v1 置 true，之后全用信封回我们。
static QJsonObject envelope(const QString &type, const QJsonObject &payload, const QString &id)
{
    return QJsonObject{
        { QStringLiteral("v"),       1 },
        { QStringLiteral("type"),    type },
        { QStringLiteral("id"),      id },
        { QStringLiteral("ts"),      QDateTime::currentMSecsSinceEpoch() },
        { QStringLiteral("payload"), payload },
    };
}

static QVariantMap jsonObjectToVariant(const QJsonObject &o)
{
    return o.toVariantMap();
}

AdminBridge::AdminBridge(QObject *parent)
    : QObject(parent)
{
    m_devices = new DeviceModel(this);
    m_logs    = new EventLogModel(this);
    m_nam     = new QNetworkAccessManager(this);
    connect(m_nam, &QNetworkAccessManager::finished,
            this, &AdminBridge::onHealthReply);
    connect(m_devices, &DeviceModel::countChanged,
            this, [this]() {
                emit deviceCountChanged();
                emit onlineCountChanged();
            });

    // 默认令牌：与本后端 CONFIG.ADMIN_TOKEN 的默认/回落链一致
    // （ADMIN_ADMIN_TOKEN → CLOUD_VIEWER_TOKEN → dev-admin-viewer-token）。
    // 生产由 --token 或设置页覆盖；不写死任何生产凭据。
    m_adminToken = QString::fromUtf8(qgetenv("ADMIN_ADMIN_TOKEN"));
    if (m_adminToken.isEmpty())
        m_adminToken = QString::fromUtf8(qgetenv("CLOUD_VIEWER_TOKEN"));
    if (m_adminToken.isEmpty())
        m_adminToken = QStringLiteral("dev-admin-viewer-token");
}

AdminBridge::~AdminBridge()
{
    disconnectFromServer();
}

bool AdminBridge::connected() const { return m_connected; }
QString AdminBridge::statusText() const { return m_status; }
QString AdminBridge::selectedUid() const { return m_selectedUid; }
QString AdminBridge::adminToken() const { return m_adminToken; }
QString AdminBridge::serverUrl() const { return m_serverUrl; }
DeviceModel *AdminBridge::devices() const { return m_devices; }
EventLogModel *AdminBridge::logs() const { return m_logs; }
int AdminBridge::onlineCount() const { return m_devices->onlineCount(); }
int AdminBridge::deviceCount() const { return m_devices->rowCount(); }
QString AdminBridge::lastError() const { return m_lastError; }
QString AdminBridge::changelogVersion() const { return m_changelogVersion; }
QString AdminBridge::changelogNotes() const { return m_changelogNotes; }
QString AdminBridge::changelogPublishedAt() const { return m_changelogPublishedAt; }
int AdminBridge::changelogCount() const { return m_changelogHistory.size(); }
QVariantList AdminBridge::changelogHistory() const { return m_changelogHistory; }

void AdminBridge::setSelectedUid(const QString &uid)
{
    if (m_selectedUid == uid)
        return;
    m_selectedUid = uid;
    emit selectedUidChanged();
}

void AdminBridge::setAdminToken(const QString &t)
{
    if (m_adminToken == t)
        return;
    m_adminToken = t;
    emit adminTokenChanged();
}

void AdminBridge::setServerUrl(const QString &u)
{
    if (m_serverUrl == u)
        return;
    m_serverUrl = u;
    // ws://host:port/ws/admin → http://host:port/health
    QUrl url(u);
    url.setScheme(QStringLiteral("http"));
    url.setPath(QStringLiteral("/health"));
    m_healthUrl = url.toString(QUrl::RemoveQuery);
    url.setPath(QStringLiteral("/api/public/changelog"));
    m_changelogUrl = url.toString(QUrl::RemoveQuery);
    emit serverUrlChanged();
}

void AdminBridge::setConnected(bool on)
{
    if (m_connected == on)
        return;
    m_connected = on;
    emit connectedChanged();
}

void AdminBridge::setStatus(const QString &s)
{
    if (m_status == s)
        return;
    m_status = s;
    emit statusTextChanged();
}

void AdminBridge::setLastError(const QString &s)
{
    if (m_lastError == s)
        return;
    m_lastError = s;
    emit lastErrorChanged();
}

void AdminBridge::log(const QString &level, const QString &source, const QString &text)
{
    m_logs->append(level, source, text);
}

void AdminBridge::connectToServer()
{
    if (m_socket) {
        if (m_socket->state() == QAbstractSocket::ConnectedState
            || m_socket->state() == QAbstractSocket::ConnectingState)
            return;
        m_socket->deleteLater();
        m_socket = nullptr;
    }
    setLastError(QString());
    setStatus(QStringLiteral("连接中…"));
    log(QStringLiteral("info"), QStringLiteral("bridge"),
        QStringLiteral("连接 ") + m_serverUrl);

    m_socket = new QWebSocket(QString(), QWebSocketProtocol::VersionLatest, this);
    connect(m_socket, &QWebSocket::connected, this, &AdminBridge::onConnected);
    connect(m_socket, &QWebSocket::disconnected, this, &AdminBridge::onDisconnected);
    connect(m_socket, &QWebSocket::textMessageReceived, this, &AdminBridge::onTextMessage);
    connect(m_socket, &QWebSocket::binaryMessageReceived, this, &AdminBridge::onBinaryMessage);
#if QT_VERSION >= QT_VERSION_CHECK(6, 5, 0)
    connect(m_socket, &QWebSocket::errorOccurred, this, &AdminBridge::onSocketError);
#else
    connect(m_socket, SIGNAL(error(QAbstractSocket::SocketError)), this, SLOT(onSocketError()));
#endif
    m_socket->open(QUrl(m_serverUrl));
}

void AdminBridge::disconnectFromServer()
{
    if (!m_socket)
        return;
    m_socket->close(QWebSocketProtocol::CloseCodeNormal, QStringLiteral("admin closed"));
    m_socket->deleteLater();
    m_socket = nullptr;
    setConnected(false);
    setStatus(QStringLiteral("已断开"));
}

void AdminBridge::onConnected()
{
    setConnected(true);
    setStatus(QStringLiteral("已连接 · 鉴权中"));
    log(QStringLiteral("ok"), QStringLiteral("bridge"), QStringLiteral("WebSocket 已建立"));
    // 首条必须 auth（v1 信封）。服务端 handleAdminHandshake 只认这个 type。
    QJsonObject pay;
    pay.insert(QStringLiteral("token"), m_adminToken);
    sendEnvelope(QStringLiteral("auth"), pay);
}

void AdminBridge::onDisconnected()
{
    setConnected(false);
    setStatus(QStringLiteral("连接断开"));
    m_onlineUids.clear();
    log(QStringLiteral("warn"), QStringLiteral("bridge"), QStringLiteral("WebSocket 断开"));
    // 3 秒自动重连（仅隔离实例；生产可关）。不阻塞 UI 线程。
    QTimer::singleShot(3000, this, [this]() {
        if (!m_connected)
            connectToServer();
    });
}

void AdminBridge::onSocketError()
{
    if (!m_socket)
        return;
    const QString e = m_socket->errorString();
    setLastError(e);
    setStatus(QStringLiteral("连接错误"));
    log(QStringLiteral("error"), QStringLiteral("bridge"), e);
}

void AdminBridge::sendEnvelope(const QString &type, const QJsonObject &payload, const QString &id)
{
    if (!m_socket || m_socket->state() != QAbstractSocket::ConnectedState)
        return;
    const QJsonDocument doc(envelope(type, payload, id));
    m_socket->sendTextMessage(QString::fromUtf8(doc.toJson(QJsonDocument::Compact)));
}

void AdminBridge::onTextMessage(const QString &msg)
{
    const QJsonDocument doc = QJsonDocument::fromJson(msg.toUtf8());
    if (!doc.isObject()) {
        log(QStringLiteral("warn"), QStringLiteral("server"),
            QStringLiteral("非对象消息，已忽略（前 80 字）：") + msg.left(80));
        return;
    }
    const QJsonObject o = doc.object();
    // 服务端 v1：{v:1,type,id,ts,payload}；兼容扁平（把非信封字段当 payload）。
    const QString type = o.value(QStringLiteral("type")).toString();
    if (type.isEmpty()) {
        log(QStringLiteral("warn"), QStringLiteral("server"), QStringLiteral("消息缺 type"));
        return;
    }
    QJsonObject payload;
    if (o.contains(QStringLiteral("payload")) && o.value(QStringLiteral("payload")).isObject())
        payload = o.value(QStringLiteral("payload")).toObject();
    else {
        payload = o;
        for (const QString &k : { QStringLiteral("v"), QStringLiteral("type"),
                                  QStringLiteral("id"), QStringLiteral("ts") })
            payload.remove(k);
    }
    const QString id = o.value(QStringLiteral("id")).toString();
    handleMessage(type, payload, id);
}

void AdminBridge::onBinaryMessage(const QByteArray &data)
{
    // 二进制帧（现役 JPEG / 未来 H264）：桥只记账与转发信号，不解析内容。
    // 真要显示画面由后续 image provider 消费；此处零拷贝上抛信号（§10.9 不解析业务数据）。
    log(QStringLiteral("info"), QStringLiteral("frame"),
        QStringLiteral("收到二进制帧 %1 字节").arg(data.size()));
    emit uplink(QStringLiteral("frame"), QVariantMap{}, m_selectedUid);
}

void AdminBridge::handleMessage(const QString &type, const QJsonObject &payload, const QString &id)
{
    if (type == QLatin1String("admin-ready")) {
        setStatus(QStringLiteral("已鉴权 · 正在同步设备"));
        log(QStringLiteral("ok"), QStringLiteral("server"),
            QStringLiteral("鉴权成功，在线管理端 %1").arg(payload.value(QStringLiteral("viewers")).toInt()));
        // 设备表本身不带在线态：并行拉 /health 的 gateway.agentList；
        // 更新日志同源（只读 ota 清单），鉴权成功后拉一次即可，不随 poll 反复拉。
        refreshHealth();
        refreshChangelog();
        return;
    }
    if (type == QLatin1String("devices")) {
        const QJsonArray arr = payload.value(QStringLiteral("devices")).toArray();
        QVariantList rows;
        rows.reserve(arr.size());
        for (const QJsonValue &v : arr)
            rows.append(v.toObject().toVariantMap());
        m_devices->setDevices(rows);
        m_devices->applyOnlineSet(m_onlineUids);
        log(QStringLiteral("ok"), QStringLiteral("server"),
            QStringLiteral("设备表 %1 台").arg(rows.size()));
        emit devicesReceived(rows.size());
        return;
    }
    if (type == QLatin1String("devices-changed")) {
        const QString uid = payload.value(QStringLiteral("uid")).toString();
        const bool on = payload.value(QStringLiteral("online")).toBool();
        if (on)
            m_onlineUids.insert(uid);
        else
            m_onlineUids.remove(uid);
        m_devices->setOnline(uid, on);
        // 新设备上线但表里还没有行 ⇒ 主动重拉（不臆造行）
        if (on && m_devices->indexOf(uid) < 0)
            refreshDevices();
        log(QStringLiteral("info"), QStringLiteral("server"),
            QStringLiteral("设备 %1 %2").arg(uid, on ? QStringLiteral("上线") : QStringLiteral("离线")));
        return;
    }
    if (type == QLatin1String("device-offline")) {
        const QString uid = payload.value(QStringLiteral("uid")).toString();
        m_onlineUids.remove(uid);
        m_devices->setOnline(uid, false);
        log(QStringLiteral("warn"), QStringLiteral("server"),
            QStringLiteral("订阅的设备离线：%1（%2）")
                .arg(uid, payload.value(QStringLiteral("reason")).toString()));
        return;
    }
    if (type == QLatin1String("subscribed")) {
        const QString uid = payload.value(QStringLiteral("uid")).toString();
        setSelectedUid(uid);
        log(QStringLiteral("ok"), QStringLiteral("server"), QStringLiteral("已订阅 %1").arg(uid));
        return;
    }
    if (type == QLatin1String("instruction-ack")) {
        const QString ackId = payload.value(QStringLiteral("id")).toString();
        const int sent = payload.value(QStringLiteral("sent")).toInt(1);
        log(QStringLiteral("ok"), QStringLiteral("router"),
            QStringLiteral("指令 %1 已下发 %2 台").arg(ackId).arg(sent));
        emit instructionAck(ackId, sent);
        return;
    }
    if (type == QLatin1String("error")) {
        const QString code = payload.value(QStringLiteral("code")).toString();
        const QString message = payload.value(QStringLiteral("message")).toString();
        setLastError(code + QStringLiteral("：") + message);
        log(QStringLiteral("error"), QStringLiteral("server"), code + QStringLiteral("：") + message);
        return;
    }
    // 其余上行白名单消息：原样上抛（QML 只 bind，不解析 JSON 字符串）
    emit uplink(type, jsonObjectToVariant(payload), m_selectedUid);
    log(QStringLiteral("info"), QStringLiteral("uplink"), type);
}

void AdminBridge::refreshDevices()
{
    sendEnvelope(QStringLiteral("devices"), QJsonObject{});
}

void AdminBridge::refreshHealth()
{
    // 注意大括号初始化：`QNetworkRequest req(QUrl(...))` 会被 MSVC 解析成
    // 「函数声明」（most vexing parse），随后 req 是函数指针 ⇒
    // C2228 ".setTransferTimeout 左边不是类" + C2665 get 无重载匹配。
    QNetworkRequest req{ QUrl(m_healthUrl) };
    req.setTransferTimeout(3000);
    m_nam->get(req);
}

void AdminBridge::refreshChangelog()
{
    // GET /api/public/changelog：与 /health 共用 m_nam 的 finished 统一回调，
    // 在 onHealthReply 里按 reply->url().path() 分流（见下）。
    QNetworkRequest req{ QUrl(m_changelogUrl) };
    req.setTransferTimeout(3000);
    m_nam->get(req);
}

void AdminBridge::onHealthReply(QNetworkReply *reply)
{
    reply->deleteLater();
    // 统一回调：/health 与 /api/public/changelog 都进这里，按路径分流。
    // 不分辨会把 changelog 载荷当 /health 解析，静默清空在线集合。
    const QString path = reply->url().path();
    if (reply->error() != QNetworkReply::NoError) {
        log(QStringLiteral("warn"), QStringLiteral("http"),
            QStringLiteral("%1 拉取失败：%2").arg(path, reply->errorString()));
        return;
    }
    const QJsonDocument doc = QJsonDocument::fromJson(reply->readAll());
    if (!doc.isObject())
        return;
    if (path.endsWith(QStringLiteral("/changelog"))) {
        parseChangelogReply(doc.object());
        return;
    }
    applyOnlineFromHealth(doc.object());
}

void AdminBridge::parseChangelogReply(const QJsonObject &root)
{
    // QML 只消费这几个扁平字段，不解析原始 JSON（§10.9）；
    // 端点 /api/public/changelog 的载荷同源 Stelarith-cloud/ota-*.json。
    const QJsonObject latest = root.value(QStringLiteral("latest")).toObject();
    m_changelogVersion = latest.value(QStringLiteral("version")).toString();
    m_changelogNotes = latest.value(QStringLiteral("notes")).toString();
    m_changelogPublishedAt = latest.value(QStringLiteral("publishedAt")).toString();
    const QJsonArray entries = root.value(QStringLiteral("entries")).toArray();
    QVariantList history;
    history.reserve(entries.size());
    for (const QJsonValue &v : entries)
        history.append(v.toObject().toVariantMap());
    m_changelogHistory = history;
    log(QStringLiteral("ok"), QStringLiteral("changelog"),
        QStringLiteral("更新日志 %1 · %2 版").arg(m_changelogVersion).arg(history.size()));
    emit changelogChanged();
}

void AdminBridge::applyOnlineFromHealth(const QJsonObject &root)
{
    const QJsonObject gw = root.value(QStringLiteral("gateway")).toObject();
    QSet<QString> uids;
    const QJsonArray list = gw.value(QStringLiteral("agentList")).toArray();
    for (const QJsonValue &v : list) {
        const QString uid = v.toObject().value(QStringLiteral("uid")).toString();
        if (!uid.isEmpty())
            uids.insert(uid);
    }
    m_onlineUids = uids;
    m_devices->applyOnlineSet(uids);
    log(QStringLiteral("ok"), QStringLiteral("health"),
        QStringLiteral("在线设备 %1 台").arg(uids.size()));
    Q_UNUSED(root)
}

QString AdminBridge::sendInstruction(const QString &action,
                                     const QVariantMap &params,
                                     const QString &uid,
                                     const QString &schoolId,
                                     const QString &classId)
{
    if (action.trimmed().isEmpty())
        return QString();
    const QString id = QStringLiteral("a-%1-%2")
                           .arg(QDateTime::currentMSecsSinceEpoch())
                           .arg(++m_msgSeq);
    QJsonObject pay;
    pay.insert(QStringLiteral("uid"), uid);
    pay.insert(QStringLiteral("schoolId"), schoolId);
    pay.insert(QStringLiteral("classId"), classId);
    pay.insert(QStringLiteral("action"), action);
    pay.insert(QStringLiteral("params"), QJsonObject::fromVariantMap(params));
    sendEnvelope(QStringLiteral("instruction"), pay, id);
    log(QStringLiteral("info"), QStringLiteral("router"),
        QStringLiteral("下发 %1 → %2").arg(action, uid.isEmpty() ? QStringLiteral("全班") : uid));
    return id;
}

void AdminBridge::selectDevice(const QString &uid)
{
    if (uid.isEmpty())
        return;
    setSelectedUid(uid);
    QJsonObject pay;
    pay.insert(QStringLiteral("uid"), uid);
    sendEnvelope(QStringLiteral("subscribe"), pay);
}

void AdminBridge::pollOnce()
{
    if (!m_connected)
        return;
    refreshHealth();
    refreshDevices();
}
