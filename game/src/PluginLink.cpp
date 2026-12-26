#include "PluginLink.h"

#include "StelarithPluginSDK.h"

#include <QDebug>
#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QProcessEnvironment>

PluginLink::PluginLink(const QString &manifestPath, QObject *parent)
    : QObject(parent)
{
    QJsonObject manifest;
    QFile f(manifestPath);
    if (f.open(QIODevice::ReadOnly)) manifest = QJsonDocument::fromJson(f.readAll()).object();
    if (manifest.isEmpty()) {
        manifest = QJsonObject{
            {QStringLiteral("id"), QStringLiteral("game")},
            {QStringLiteral("name"), QStringLiteral("ENDFIELD 音游")},
            {QStringLiteral("version"), QStringLiteral("1.2.7")},
        };
    }

    QString port = qEnvironmentVariable("STE_PLUGIN_PORT").trimmed();
    m_port = port;
    m_hasPort = !port.isEmpty();
    if (port.isEmpty()) return;

    m_client = new StelarithPlugin::PluginClient(this);
    m_client->setManifest(manifest);
    m_client->setAutoReconnect(true);
    m_client->setActionHandler(QStringLiteral("game.launch"), [this](const QJsonObject &) {
        emit launchRequested();
        return QJsonObject{{QStringLiteral("result"), QStringLiteral("ok")},
                           {QStringLiteral("data"), QJsonObject{{QStringLiteral("opened"), true}}}};
    });
    m_client->setActionHandler(QStringLiteral("game.status"), [this](const QJsonObject &) {
        QJsonObject data{{QStringLiteral("version"), QStringLiteral("1.2.7")},
                         {QStringLiteral("plugin"), QStringLiteral("game")}};
        if (m_statusProvider) {
            const QJsonObject extra = m_statusProvider();
            for (auto it = extra.begin(); it != extra.end(); ++it) data.insert(it.key(), it.value());
        }
        return QJsonObject{{QStringLiteral("result"), QStringLiteral("ok")}, {QStringLiteral("data"), data}};
    });
    QObject::connect(m_client, &StelarithPlugin::PluginClient::welcomed, this, [this](bool ok, const QString &err) {
        m_welcomed = ok;
        if (!ok) qWarning().noquote() << "[plugin] host rejected hello:" << err;
        else qInfo().noquote() << "[plugin] host handshake ok";
        emit welcomeChanged(ok);
    });
}

void PluginLink::setStatusProvider(std::function<QJsonObject()> fn)
{
    m_statusProvider = std::move(fn);
}

void PluginLink::setActionHandler(const QString &action, ActionHandler h)
{
    if (m_client) m_client->setActionHandler(action, std::move(h));
}

void PluginLink::connectToHost()
{
    if (!m_client || !m_hasPort) return;
    m_client->connectToHost(QStringLiteral("ws://127.0.0.1:") + m_port);
}

bool PluginLink::sendNotify(const QJsonObject &params)
{
    if (!m_client || !m_welcomed) return false;
    m_client->notify(params);
    return true;
}

void PluginLink::setIsland(const QString &title, const QString &desc, int durationMs)
{
    if (!m_client || !m_welcomed) return;
    m_client->islandShow(title, desc, QStringLiteral("music"), 1, durationMs);
}