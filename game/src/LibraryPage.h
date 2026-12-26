#pragma once

#include "Leaderboard.h"
#include "SongCatalog.h"

#include <QAbstractListModel>
#include <QImage>
#include <QStyledItemDelegate>
#include <QTimer>
#include <QWidget>

class ElaListView;
class ElaPushButton;
class ElaText;

class SongListModel : public QAbstractListModel
{
    Q_OBJECT
public:
    enum Roles { IdRole = Qt::UserRole + 1, TitleRole, SubRole, MetaRole, BuiltinRole };
    explicit SongListModel(QObject *parent = nullptr) : QAbstractListModel(parent) {}
    void setSongs(const QVector<SongEntry> &songs);
    int rowCount(const QModelIndex &parent = QModelIndex()) const override;
    QVariant data(const QModelIndex &index, int role) const override;

private:
    QVector<SongEntry> m_songs;
};

class SongDelegate : public QStyledItemDelegate
{
    Q_OBJECT
public:
    using QStyledItemDelegate::QStyledItemDelegate;
    void paint(QPainter *p, const QStyleOptionViewItem &opt, const QModelIndex &idx) const override;
    QSize sizeHint(const QStyleOptionViewItem &opt, const QModelIndex &idx) const override;
};

// 曲库中心：左侧歌单（内置 + 导入），右侧曲目详情 / 最佳成绩 / 播放 / 导入 / 移出 / 刷新。
class LibraryPage : public QWidget
{
    Q_OBJECT
public:
    explicit LibraryPage(QWidget *parent = nullptr);

    void setLeaderboard(const LeaderboardStore *board) { m_board = board; }
    void setSongs(const QVector<SongEntry> &songs, const QString &selectedId);
    void setSelectedSong(const QString &songId);
    QString selectedId() const;
    void toast(const QString &msg, bool error = false);

signals:
    void playRequested(const QString &songId);
    void importRequested();
    void removeRequested(const QString &songId);
    void refreshRequested();
    void selectionChanged(const QString &songId);

protected:
    void paintEvent(QPaintEvent *event) override;
    void resizeEvent(QResizeEvent *event) override;
    void keyPressEvent(QKeyEvent *event) override;

private:
    ElaListView *m_list = nullptr;
    SongListModel *m_model = nullptr;
    ElaPushButton *m_playBtn = nullptr;
    ElaPushButton *m_importBtn = nullptr;
    ElaPushButton *m_removeBtn = nullptr;
    ElaPushButton *m_refreshBtn = nullptr;
    ElaText *m_toast = nullptr;
    QTimer m_toastTimer;
    const LeaderboardStore *m_board = nullptr;
    QVector<SongEntry> m_songs;
    int m_current = 0;
    QImage m_poster;
    QString m_posterPath;
    bool m_toastError = false;

    const SongEntry *current() const;
    void loadPoster();
    void syncButtons();

    friend class SongDelegate;
};