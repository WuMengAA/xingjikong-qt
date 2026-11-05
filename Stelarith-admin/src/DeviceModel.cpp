#include "DeviceModel.h"

DeviceModel::DeviceModel(QObject *parent)
    : QAbstractListModel(parent)
{
}

int DeviceModel::rowCount(const QModelIndex &parent) const
{
    if (parent.isValid())
        return 0;
    return m_rows.size();
}

QVariant DeviceModel::data(const QModelIndex &index, int role) const
{
    if (!index.isValid() || index.row() < 0 || index.row() >= m_rows.size())
        return {};
    const Row &r = m_rows.at(index.row());
    switch (role) {
    case UidRole:     return r.uid;
    case NameRole:    return r.name;
    case SchoolRole:  return r.schoolId;
    case ClassRole:   return r.classId;
    case OnlineRole:  return r.online;
    case VersionRole: return r.version;
    case DeviceRole:  return r.deviceRole;
    case MacRole:     return r.mac;
    default:          return {};
    }
}

QHash<int, QByteArray> DeviceModel::roleNames() const
{
    return {
        { UidRole,     "uid" },
        { NameRole,    "name" },
        { SchoolRole,  "schoolId" },
        { ClassRole,   "classId" },
        { OnlineRole,  "online" },
        { VersionRole, "version" },
        { DeviceRole,  "deviceRole" },
        { MacRole,     "mac" },
    };
}

int DeviceModel::onlineCount() const
{
    int n = 0;
    for (const Row &r : m_rows)
        if (r.online)
            ++n;
    return n;
}

QVariantMap DeviceModel::get(int row) const
{
    if (row < 0 || row >= m_rows.size())
        return {};
    const Row &r = m_rows.at(row);
    return {
        { QStringLiteral("uid"),        r.uid },
        { QStringLiteral("name"),       r.name },
        { QStringLiteral("schoolId"),   r.schoolId },
        { QStringLiteral("classId"),    r.classId },
        { QStringLiteral("online"),     r.online },
        { QStringLiteral("version"),    r.version },
        { QStringLiteral("deviceRole"), r.deviceRole },
        { QStringLiteral("mac"),        r.mac },
    };
}

int DeviceModel::indexOf(const QString &uid) const
{
    for (int i = 0; i < m_rows.size(); ++i)
        if (m_rows.at(i).uid == uid)
            return i;
    return -1;
}

void DeviceModel::setDevices(const QVariantList &rows)
{
    QHash<QString, bool> onlineBefore;
    onlineBefore.reserve(m_rows.size());
    for (const Row &r : m_rows)
        onlineBefore.insert(r.uid, r.online);

    QList<Row> next;
    next.reserve(rows.size());
    for (const QVariant &v : rows) {
        const QVariantMap m = v.toMap();
        const QString uid = m.value(QStringLiteral("id"),
                                    m.value(QStringLiteral("uid"))).toString();
        if (uid.isEmpty())
            continue;
        Row r;
        r.uid        = uid;
        r.name       = m.value(QStringLiteral("name")).toString();
        r.schoolId   = m.value(QStringLiteral("school_id")).toString();
        r.classId    = m.value(QStringLiteral("class_id")).toString();
        r.version    = m.value(QStringLiteral("version")).toString();
        r.deviceRole = m.value(QStringLiteral("role")).toString();
        r.mac        = m.value(QStringLiteral("mac")).toString();
        // 后端行自带 status 时优先采信；否则沿用上一份在线态（重拉不闪断）
        const QString st = m.value(QStringLiteral("status")).toString();
        if (!st.isEmpty())
            r.online = (st == QLatin1String("online"));
        else
            r.online = onlineBefore.value(uid, false);
        next.append(r);
    }

    const int oldN = m_rows.size();
    beginResetModel();
    m_rows = next;
    endResetModel();
    if (oldN != m_rows.size())
        emit countChanged();
    else
        emit countChanged();   // 在线态也可能变了，一并通知
}

void DeviceModel::setOnline(const QString &uid, bool on)
{
    const int i = indexOf(uid);
    if (i < 0)
        return;   // 设备不在表里（新注册）：交给上层重拉 devices，不臆造行
    if (m_rows[i].online == on)
        return;
    m_rows[i].online = on;
    const QModelIndex idx = index(i, 0);
    emit dataChanged(idx, idx, { OnlineRole });
    emit countChanged();
}

void DeviceModel::applyOnlineSet(const QSet<QString> &uids)
{
    bool changed = false;
    for (int i = 0; i < m_rows.size(); ++i) {
        const bool on = uids.contains(m_rows.at(i).uid);
        if (m_rows[i].online != on) {
            m_rows[i].online = on;
            changed = true;
        }
    }
    if (changed) {
        emit dataChanged(index(0, 0), index(m_rows.size() - 1, 0), { OnlineRole });
        emit countChanged();
    }
}

void DeviceModel::clear()
{
    if (m_rows.isEmpty())
        return;
    beginResetModel();
    m_rows.clear();
    endResetModel();
    emit countChanged();
}
