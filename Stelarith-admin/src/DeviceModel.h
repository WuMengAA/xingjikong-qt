#pragma once

#include <QAbstractListModel>
#include <QVariantList>
#include <QVariantMap>
#include <QStringList>
#include <QSet>

// 设备清单强类型模型（AGENTS.md §10.7：列表数据一律 QAbstractListModel + roleNames，
// 严禁把 QVariantList / QJsonObject 当模型直接喂 QML）。
//
// 数据来源：新后端 /ws/admin 的 `devices` 消息（行字段 school_id/class_id/id/name/
// mac/status/version/role），在线态另由 /health 的 gateway.agentList 与
// `devices-changed` 消息合并 —— 后端设备表本身不带在线态，别指望它给。
class DeviceModel : public QAbstractListModel
{
    Q_OBJECT
    Q_PROPERTY(int count READ rowCount NOTIFY countChanged)
    Q_PROPERTY(int onlineCount READ onlineCount NOTIFY countChanged)

public:
    enum Roles {
        UidRole = Qt::UserRole + 1,
        NameRole,
        SchoolRole,
        ClassRole,
        OnlineRole,
        VersionRole,
        DeviceRole,
        MacRole,
    };
    Q_ENUM(Roles)

    explicit DeviceModel(QObject *parent = nullptr);

    int rowCount(const QModelIndex &parent = QModelIndex()) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;

    int onlineCount() const;

    Q_INVOKABLE QVariantMap get(int row) const;
    Q_INVOKABLE int indexOf(const QString &uid) const;

public slots:
    // 整表替换（后端 devices 消息）。保留既有在线态，避免重拉时闪一下"全部离线"。
    void setDevices(const QVariantList &rows);
    void setOnline(const QString &uid, bool on);
    void applyOnlineSet(const QSet<QString> &uids);
    void clear();

signals:
    void countChanged();

private:
    struct Row {
        QString uid, name, schoolId, classId, version, deviceRole, mac;
        bool online = false;
    };
    QList<Row> m_rows;
};
