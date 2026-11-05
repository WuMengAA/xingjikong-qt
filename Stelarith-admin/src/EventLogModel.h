#pragma once

#include <QAbstractListModel>
#include <QVariantList>
#include <QDateTime>

// 事件流水强类型模型（§10.7）。数据源：/ws/admin 上行消息 + 本地桥自身状态变更。
// 只记展示用日志，不做业务判断；QML 只 bind，不解析 JSON。
class EventLogModel : public QAbstractListModel
{
    Q_OBJECT
    Q_PROPERTY(int count READ rowCount NOTIFY countChanged)

public:
    enum Roles {
        TimeRole = Qt::UserRole + 1,
        LevelRole,
        SourceRole,
        TextRole,
    };
    Q_ENUM(Roles)

    explicit EventLogModel(QObject *parent = nullptr);

    int rowCount(const QModelIndex &parent = QModelIndex()) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;

    // 上限 200 条，防止长时间运行无界增长（与 PluginUiLimits 同量级）。
    Q_INVOKABLE void append(const QString &level, const QString &source, const QString &text);
    Q_INVOKABLE void clear();

signals:
    void countChanged();

private:
    struct Row {
        QString time, level, source, text;
    };
    QList<Row> m_rows;
    static constexpr int kMax = 200;
};
