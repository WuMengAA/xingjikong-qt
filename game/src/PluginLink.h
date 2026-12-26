#pragma once

#include <QJsonObject>
#include <QObject>
#include <QString>
#include <functional>

namespace StelarithPlugin { class PluginClient; }

// Optional host bridge: only active when Stelarith-control-qt launched us as a plugin
// (env STE_PLUGIN_PORT is set by PluginHost). Standalone runs never open a socket.
class PluginLink : public QObject
{
    Q_OBJECT
public:
    explicit PluginLink(const QString &manifestPath, QObject *parent = nullptr);

    void connectToHost();
    bool isPluginLaunched() const { return m_hasPort; }
    bool isWelcomed() const { return m_welcomed; }
    QString port() const { return m_port; }
    void setStatusProvider(std::function<QJsonObject()> fn);
    using ActionHandler = std::function<QJsonObject(const QJsonObject &)>;
    void setActionHandler(const QString &action, ActionHandler h); // 需在 connectToHost 之前注册

    // 经宿主 notify api 推一条通知（权限 notify / island）。返回 false 表示当前没握手、未发出。
    bool sendNotify(const QJsonObject &params);
    void setIsland(const QString &title, const QString &desc, int durationMs = 4500);

signals:
    void launchRequested();
    void welcomeChanged(bool ok);   // 握手成功/断开都会发

private:
    StelarithPlugin::PluginClient *m_client = nullptr;
    bool m_hasPort = false;
    bool m_welcomed = false;
    QString m_port;
    std::function<QJsonObject()> m_statusProvider;
};