#pragma once

#include "Leaderboard.h"
#include "SongCatalog.h"

#include <QAbstractListModel>
#include <QStyledItemDelegate>
#include <QWidget>

class ElaComboBox;
class ElaListView;
class ElaPushButton;
class ElaText;

class RankListModel : public QAbstractListModel
{
    Q_OBJECT
public:
    enum Roles {
        PlayerRole = Qt::UserRole + 1, ScoreRole, AccRole, GradeRole, ComboRole, TimeRole,
        PerfectRole, GoodRole, MissRole, RankNoRole
    };
    explicit RankListModel(QObject *parent = nullptr) : QAbstractListModel(parent) {}
    void setRows(const QVector<ScoreRecord> &rows);
    int rowCount(const QModelIndex &parent = QModelIndex()) const override;
    QVariant data(const QModelIndex &index, int role) const override;

private:
    QVector<ScoreRecord> m_rows;
};

class RankDelegate : public QStyledItemDelegate
{
    Q_OBJECT
public:
    using QStyledItemDelegate::QStyledItemDelegate;
    void paint(QPainter *p, const QStyleOptionViewItem &opt, const QModelIndex &idx) const override;
    QSize sizeHint(const QStyleOptionViewItem &opt, const QModelIndex &idx) const override;
};

// 排行榜：按曲目 + 难度分组的本机 TOP 50（只记手动游玩；AUTOPLAY 演示不入榜）。
class LeaderboardPage : public QWidget
{
    Q_OBJECT
public:
    explicit LeaderboardPage(QWidget *parent = nullptr);

    void setBoard(LeaderboardStore *board) { m_board = board; }
    void reload(const QVector<SongEntry> &songs);
    void setFilter(const QString &songId, const QString &diff);
    void refresh();
    QString currentSongId() const;
    QString currentDiff() const;

signals:
    void recordCleared();

protected:
    void paintEvent(QPaintEvent *event) override;
    void resizeEvent(QResizeEvent *event) override;

private:
    LeaderboardStore *m_board = nullptr;
    ElaComboBox *m_songBox = nullptr;
    ElaComboBox *m_diffBox = nullptr;
    ElaListView *m_list = nullptr;
    RankListModel *m_model = nullptr;
    ElaPushButton *m_clearBtn = nullptr;
    ElaText *m_note = nullptr;
};