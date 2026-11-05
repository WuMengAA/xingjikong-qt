#include "EventLogModel.h"

EventLogModel::EventLogModel(QObject *parent)
    : QAbstractListModel(parent)
{
}

int EventLogModel::rowCount(const QModelIndex &parent) const
{
    if (parent.isValid())
        return 0;
    return m_rows.size();
}

QVariant EventLogModel::data(const QModelIndex &index, int role) const
{
    if (!index.isValid() || index.row() < 0 || index.row() >= m_rows.size())
        return {};
    const Row &r = m_rows.at(index.row());
    switch (role) {
    case TimeRole:   return r.time;
    case LevelRole:  return r.level;
    case SourceRole: return r.source;
    case TextRole:   return r.text;
    default:         return {};
    }
}

QHash<int, QByteArray> EventLogModel::roleNames() const
{
    return {
        { TimeRole,   "time" },
        { LevelRole,  "level" },
        { SourceRole, "source" },
        { TextRole,   "text" },
    };
}

void EventLogModel::append(const QString &level, const QString &source, const QString &text)
{
    Row r;
    r.time   = QDateTime::currentDateTime().toString(QStringLiteral("HH:mm:ss"));
    r.level  = level;
    r.source = source;
    r.text   = text;

    const bool overflow = m_rows.size() >= kMax;
    const int dropRow = overflow ? 0 : -1;
    if (overflow) {
        beginRemoveRows(QModelIndex(), 0, 0);
        m_rows.removeFirst();
        endRemoveRows();
    }
    const int at = m_rows.size();
    beginInsertRows(QModelIndex(), at, at);
    m_rows.append(r);
    endInsertRows();
    emit countChanged();
    Q_UNUSED(dropRow)
}

void EventLogModel::clear()
{
    if (m_rows.isEmpty())
        return;
    beginResetModel();
    m_rows.clear();
    endResetModel();
    emit countChanged();
}
