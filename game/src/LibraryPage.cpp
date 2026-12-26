#include "LibraryPage.h"

#include "UiStyle.h"

#include "ElaListView.h"
#include "ElaPushButton.h"
#include "ElaText.h"

#include <QFileInfo>
#include <QFontMetricsF>
#include <QKeyEvent>
#include <QLinearGradient>
#include <QPainter>
#include <QPainterPath>
#include <algorithm>

namespace {

struct LibLayout {
    QRectF left, right, poster, btnPlay, btnImport, btnRemove, btnRefresh, list, toast;
};

LibLayout computeLib(const QSize &sz)
{
    LibLayout L;
    const double W = std::max(960, sz.width());
    const double H = std::max(600, sz.height());
    const double top = 56.0, gap = 20.0, pad = 20.0;
    L.left = QRectF(24.0, top, std::clamp(W * 0.36, 340.0, 500.0), H - top - 20.0);
    L.right = QRectF(L.left.right() + gap, top, W - L.left.right() - gap - 24.0, H - top - 20.0);
    const double pw = std::min(L.right.width() * 0.42, 340.0);
    L.poster = QRectF(L.right.x() + pad, L.right.y() + 56.0, pw, pw * 9.0 / 16.0);
    L.btnPlay = QRectF(L.right.x() + pad, L.right.bottom() - pad - 52.0, L.right.width() - 2 * pad, 52.0);
    const double rowY = L.btnPlay.y() - 12.0 - 40.0;
    const double bw = (L.right.width() - 2 * pad - 24.0) / 3.0;
    L.btnImport = QRectF(L.right.x() + pad, rowY, bw, 40.0);
    L.btnRemove = QRectF(L.btnImport.right() + 12.0, rowY, bw, 40.0);
    L.btnRefresh = QRectF(L.btnRemove.right() + 12.0, rowY, bw, 40.0);
    L.list = QRectF(L.left.x() + 10.0, L.left.y() + 48.0, L.left.width() - 20.0, L.left.height() - 48.0 - 50.0);
    L.toast = QRectF(L.left.x() + 14.0, L.left.bottom() - 44.0, L.left.width() - 28.0, 32.0);
    return L;
}

QString mmss(double sec)
{
    const int s = std::max(0, static_cast<int>(sec + 0.5));
    return QStringLiteral("%1:%2").arg(s / 60).arg(s % 60, 2, 10, QLatin1Char('0'));
}

} // namespace

void SongListModel::setSongs(const QVector<SongEntry> &songs)
{
    beginResetModel();
    m_songs = songs;
    endResetModel();
}

int SongListModel::rowCount(const QModelIndex &parent) const
{
    return parent.isValid() ? 0 : m_songs.size();
}

QVariant SongListModel::data(const QModelIndex &index, int role) const
{
    if (!index.isValid() || index.row() < 0 || index.row() >= m_songs.size()) return QVariant();
    const SongEntry &s = m_songs[index.row()];
    switch (role) {
    case IdRole: return s.id;
    case TitleRole: return s.title;
    case SubRole: return s.subtitle.isEmpty() ? s.artist : s.subtitle;
    case MetaRole: return QStringLiteral("%1 BPM · %2 · %3 键").arg(static_cast<int>(s.bpm + 0.5)).arg(mmss(s.duration)).arg(s.standardCount);
    case BuiltinRole: return s.builtin;
    case Qt::UserRole: return s.id;
    default: return QVariant();
    }
}

void SongDelegate::paint(QPainter *p, const QStyleOptionViewItem &opt, const QModelIndex &idx) const
{
    p->save();
    p->setRenderHint(QPainter::Antialiasing, true);
    p->setRenderHint(QPainter::TextAntialiasing, true);
    const bool sel = opt.state & QStyle::State_Selected;
    const QString id = idx.data(SongListModel::IdRole).toString();
    const QString title = idx.data(SongListModel::TitleRole).toString();
    const QString sub = idx.data(SongListModel::SubRole).toString();
    const QString meta = idx.data(SongListModel::MetaRole).toString();
    const bool builtin = idx.data(SongListModel::BuiltinRole).toBool();
    const QRectF r = opt.rect.adjusted(0, 2, 0, -2);

    p->setPen(Qt::NoPen);
    p->setBrush(sel ? Ui::kGold : Ui::kCard);
    p->drawPath(Ui::chamfer(r.x(), r.y(), r.width(), r.height(), 8));
    p->setBrush(sel ? Ui::kInk : (builtin ? Ui::kInk : Ui::kCyan));
    p->drawRect(QRectF(r.x(), r.y() + 8, 4, r.height() - 16));

    const QFontMetricsF fmTitle(Ui::fontOf(QStringLiteral("Microsoft YaHei UI"), 15, 800));
    Ui::txt(*p, fmTitle.elidedText(title, Qt::ElideRight, r.width() - 100), r.x() + 16, r.y() + 26, 15, Ui::kInk,
            QStringLiteral("Microsoft YaHei UI"), 800);
    Ui::txt(*p, sub + QStringLiteral("  ·  ") + meta, r.x() + 16, r.y() + 47, 10.5, Ui::kDim,
            QStringLiteral("Microsoft YaHei UI"), 600);
    Ui::txt(*p, builtin ? QStringLiteral("BUILTIN") : QStringLiteral("CUSTOM"), r.right() - 12, r.y() + 27, 9,
            builtin ? Ui::kInk : QColor(13, 108, 133), QStringLiteral("Consolas"), 700, Qt::AlignRight | Qt::AlignBaseline, 0.6);
    Q_UNUSED(id);
    p->restore();
}

QSize SongDelegate::sizeHint(const QStyleOptionViewItem &opt, const QModelIndex &idx) const
{
    Q_UNUSED(opt);
    Q_UNUSED(idx);
    return QSize(200, 66);
}

LibraryPage::LibraryPage(QWidget *parent) : QWidget(parent)
{
    setObjectName(QStringLiteral("LibraryPage"));
    setFocusPolicy(Qt::StrongFocus);
    setMinimumSize(960, 600);

    m_model = new SongListModel(this);
    m_list = new ElaListView(this);
    m_list->setModel(m_model);
    m_list->setItemDelegate(new SongDelegate(m_list));
    m_list->setIsTransparent(false);
    m_list->setStyleSheet(QStringLiteral("QListView{background:#FFFFFC;border:none;outline:none;}"));
    m_list->setVerticalScrollMode(QAbstractItemView::ScrollPerPixel);
    m_list->setHorizontalScrollBarPolicy(Qt::ScrollBarAlwaysOff);
    m_list->setSelectionMode(QAbstractItemView::SingleSelection);
    m_list->setEditTriggers(QAbstractItemView::NoEditTriggers);
    m_list->setFocusPolicy(Qt::NoFocus);

    m_playBtn = new ElaPushButton(QStringLiteral("PLAY  //  开始游戏  [ ENTER ]"), this);
    m_playBtn->setObjectName(QStringLiteral("btnLibPlay"));
    m_playBtn->setIsAccent(false);
    m_playBtn->setLightDefaultColor(Ui::kGold);
    m_playBtn->setLightHoverColor(QColor(238, 255, 120));
    m_playBtn->setLightPressColor(QColor(205, 232, 50));
    m_playBtn->setLightTextColor(Ui::kInk);

    auto mkBtn = [this](const QString &t, const QColor &bg) {
        auto *b = new ElaPushButton(t, this);
        b->setIsAccent(false);
        b->setLightDefaultColor(bg);
        b->setLightHoverColor(bg.lighter(112));
        b->setLightPressColor(bg.darker(110));
        b->setLightTextColor(bg.lightness() < 90 ? QColor(240, 244, 238) : Ui::kInk);
        return b;
    };
    m_importBtn = mkBtn(QStringLiteral("IMPORT  //  导入文件夹"), Ui::kInk);
    m_removeBtn = mkBtn(QStringLiteral("REMOVE  //  移出曲库"), Ui::kOrange);
    m_refreshBtn = new ElaPushButton(QStringLiteral("REFRESH  //  刷新曲库"), this);
    m_refreshBtn->setIsAccent(false);
    m_removeBtn->setLightTextColor(QColor(255, 250, 244));

    m_toast = new ElaText(QString(), 12, this);
    m_toast->setWordWrap(false);
    m_toastTimer.setSingleShot(true);
    m_toastTimer.setInterval(6000);
    connect(&m_toastTimer, &QTimer::timeout, this, [this] {
        m_toast->clear();
        m_toastError = false;
    });

    connect(m_playBtn, &QPushButton::clicked, this, [this] {
        if (!selectedId().isEmpty()) emit playRequested(selectedId());
    });
    connect(m_importBtn, &QPushButton::clicked, this, &LibraryPage::importRequested);
    connect(m_removeBtn, &QPushButton::clicked, this, [this] {
        const SongEntry *e = current();
        if (e && !e->builtin) emit removeRequested(e->id);
    });
    connect(m_refreshBtn, &QPushButton::clicked, this, &LibraryPage::refreshRequested);
    connect(m_list->selectionModel(), &QItemSelectionModel::currentChanged, this, [this](const QModelIndex &cur, const QModelIndex &) {
        if (!cur.isValid()) return;
        m_current = cur.row();
        loadPoster();
        syncButtons();
        update();
        emit selectionChanged(selectedId());
    });
    connect(m_list, &QListView::doubleClicked, this, [this](const QModelIndex &idx) {
        if (idx.isValid()) emit playRequested(idx.data(SongListModel::IdRole).toString());
    });
}

const SongEntry *LibraryPage::current() const
{
    if (m_current < 0 || m_current >= m_songs.size()) return nullptr;
    return &m_songs[m_current];
}

QString LibraryPage::selectedId() const
{
    const SongEntry *e = current();
    return e ? e->id : QString();
}

void LibraryPage::setSongs(const QVector<SongEntry> &songs, const QString &selectedId)
{
    m_songs = songs;
    m_model->setSongs(songs);
    int row = 0;
    for (int i = 0; i < songs.size(); ++i) {
        if (songs[i].id == selectedId) { row = i; break; }
    }
    m_current = row;
    if (!songs.isEmpty()) {
        const QModelIndex idx = m_model->index(row);
        m_list->setCurrentIndex(idx);
        m_list->scrollTo(idx);
    }
    loadPoster();
    syncButtons();
    update();
}

void LibraryPage::setSelectedSong(const QString &songId)
{
    for (int i = 0; i < m_songs.size(); ++i) {
        if (m_songs[i].id == songId) {
            if (m_current != i) {
                m_current = i;
                m_list->setCurrentIndex(m_model->index(i));
                loadPoster();
                syncButtons();
                update();
            }
            return;
        }
    }
}

void LibraryPage::loadPoster()
{
    m_poster = QImage();
    m_posterPath.clear();
    const SongEntry *e = current();
    if (!e || e->posterPath.isEmpty()) return;
    if (m_poster.load(e->posterPath)) m_posterPath = e->posterPath;
}

void LibraryPage::syncButtons()
{
    const SongEntry *e = current();
    const bool has = e && !e->chartPath.isEmpty();
    m_playBtn->setEnabled(has);
    m_removeBtn->setEnabled(e && !e->builtin);
}

void LibraryPage::toast(const QString &msg, bool error)
{
    m_toastError = error;
    m_toast->setText(msg);
    m_toast->setStyleSheet(error ? QStringLiteral("color:#C2471B;background:transparent;font-weight:600;")
                                 : QStringLiteral("color:#4D7A00;background:transparent;font-weight:600;"));
    m_toastTimer.start();
}

void LibraryPage::resizeEvent(QResizeEvent *event)
{
    QWidget::resizeEvent(event);
    const LibLayout L = computeLib(size());
    m_list->setGeometry(L.list.toRect());
    m_playBtn->setGeometry(L.btnPlay.toRect());
    m_importBtn->setGeometry(L.btnImport.toRect());
    m_removeBtn->setGeometry(L.btnRemove.toRect());
    m_refreshBtn->setGeometry(L.btnRefresh.toRect());
    m_toast->setGeometry(L.toast.toRect());
}

void LibraryPage::keyPressEvent(QKeyEvent *event)
{
    if (event->key() == Qt::Key_Return || event->key() == Qt::Key_Enter) {
        if (!selectedId().isEmpty()) emit playRequested(selectedId());
        event->accept();
        return;
    }
    if (event->key() == Qt::Key_Up || event->key() == Qt::Key_Down) {
        const int d = event->key() == Qt::Key_Up ? -1 : 1;
        const int lastRow = std::max(0, static_cast<int>(m_songs.size()) - 1);
        const int next = std::clamp(m_current + d, 0, lastRow);
        if (next != m_current) {
            m_list->setCurrentIndex(m_model->index(next));
            m_list->scrollTo(m_model->index(next));
        }
        event->accept();
        return;
    }
    QWidget::keyPressEvent(event);
}

void LibraryPage::paintEvent(QPaintEvent *event)
{
    Q_UNUSED(event);
    QPainter p(this);
    p.setRenderHint(QPainter::Antialiasing, true);
    p.setRenderHint(QPainter::TextAntialiasing, true);
    const double W = width(), H = height();
    const LibLayout L = computeLib(size());
    const int customCount = std::max(0, static_cast<int>(m_songs.size()) - 1);

    Ui::paperBg(p, W, H);
    Ui::headerBar(p, W, QStringLiteral("SONG LIBRARY // 曲库中心"),
                  QStringLiteral("TRACKS %1  ·  BUILTIN 1  ·  CUSTOM %2").arg(m_songs.size()).arg(customCount));

    // left playlist panel
    p.setPen(QPen(Ui::kInk, 2.0));
    p.setBrush(Ui::kCard);
    p.drawPath(Ui::chamfer(L.left.x(), L.left.y(), L.left.width(), L.left.height(), 14));
    p.setPen(Qt::NoPen);
    p.setBrush(Ui::kInk);
    p.drawRect(QRectF(L.left.x() + 2, L.left.y() + 2, 8, 40));
    Ui::txt(p, QStringLiteral("PLAYLIST // 曲目列表"), L.left.x() + 20, L.left.y() + 28, 13.5, Ui::kInk,
            QStringLiteral("Consolas"), 700, Qt::AlignLeft | Qt::AlignBaseline, 0.4);
    Ui::txt(p, QStringLiteral("↑↓ 选择 · 双击 / ENTER 开始"), L.left.right() - 14, L.left.y() + 28, 10, Ui::kDim,
            QStringLiteral("Microsoft YaHei UI"), 600, Qt::AlignRight | Qt::AlignBaseline);
    if (m_songs.isEmpty()) {
        Ui::txt(p, QStringLiteral("曲库为空"), L.left.center().x(), L.left.center().y(), 14, Ui::kDim,
                QStringLiteral("Microsoft YaHei UI"), 600, Qt::AlignCenter);
    }

    // right detail panel
    p.setPen(QPen(Ui::kInk, 2.0));
    p.setBrush(Ui::kCard);
    p.drawPath(Ui::chamfer(L.right.x(), L.right.y(), L.right.width(), L.right.height(), 16));
    p.setPen(Qt::NoPen);
    p.setBrush(Ui::kInk);
    p.drawRect(QRectF(L.right.x() + 2, L.right.y() + 2, 8, L.right.height() - 4));
    Ui::txt(p, QStringLiteral("TRACK DETAIL // 曲目详情"), L.right.x() + 22, L.right.y() + 30, 13.5, Ui::kInk,
            QStringLiteral("Consolas"), 700, Qt::AlignLeft | Qt::AlignBaseline, 0.4);

    const SongEntry *e = current();
    if (!e) return;

    // poster
    p.setPen(QPen(Ui::kInk, 2.0));
    p.setBrush(QColor(10, 14, 13));
    p.drawPath(Ui::chamfer(L.poster.x(), L.poster.y(), L.poster.width(), L.poster.height(), 10));
    const QRectF inner = L.poster.adjusted(2, 2, -2, -2);
    if (!m_poster.isNull()) {
        const double iw = m_poster.width(), ih = m_poster.height();
        const double targetAspect = inner.width() / inner.height();
        QRectF src(0, 0, iw, ih);
        if (iw / ih > targetAspect) {
            const double nw = ih * targetAspect;
            src = QRectF((iw - nw) / 2, 0, nw, ih);
        } else {
            const double nh = iw / targetAspect;
            src = QRectF(0, (ih - nh) / 2, iw, nh);
        }
        p.save();
        p.setClipPath(Ui::chamfer(L.poster.x(), L.poster.y(), L.poster.width(), L.poster.height(), 10));
        p.drawImage(L.poster, m_poster, src);
        p.restore();
    } else {
        Ui::txt(p, QStringLiteral("NO ARTWORK"), L.poster.center().x(), L.poster.center().y(), 13,
                QColor(228, 255, 63, 170), QStringLiteral("Consolas"), 700, Qt::AlignCenter, 1.2);
    }
    QLinearGradient hg(0, L.poster.bottom() - 56, 0, L.poster.bottom());
    hg.setColorAt(0.0, QColor(5, 8, 8, 0));
    hg.setColorAt(1.0, QColor(5, 8, 8, 225));
    p.fillRect(inner, hg);
    Ui::txt(p, e->builtin ? QStringLiteral("TRACK // BUILTIN") : QStringLiteral("TRACK // CUSTOM"), L.poster.x() + 12,
            L.poster.bottom() - 12, 9.5, Ui::kGold, QStringLiteral("Consolas"), 700, Qt::AlignLeft | Qt::AlignBaseline, 0.5);

    // details to the right of poster
    const double dx = L.poster.right() + 24.0;
    const double dw = std::max(80.0, L.right.right() - 20.0 - dx);
    const QFontMetricsF fmT(Ui::fontOf(QStringLiteral("Microsoft YaHei UI"), 30, 900));
    Ui::txt(p, fmT.elidedText(e->title, Qt::ElideRight, dw), dx, L.poster.y() + 34, 30, Ui::kInk,
            QStringLiteral("Microsoft YaHei UI"), 900);
    const QFontMetricsF fmS(Ui::fontOf(QStringLiteral("Bahnschrift"), 14, 600));
    Ui::txt(p, fmS.elidedText(e->subtitle, Qt::ElideRight, dw), dx, L.poster.y() + 62, 14, Ui::kDim,
            QStringLiteral("Bahnschrift"), 600);
    Ui::txt(p, QStringLiteral("ARTIST // ") + e->artist, dx, L.poster.y() + 90, 12, Ui::kInk,
            QStringLiteral("Microsoft YaHei UI"), 600);
    // source chip
    {
        const QRectF chip(dx, L.poster.y() + 104, 118, 24);
        p.setPen(Qt::NoPen);
        p.setBrush(e->builtin ? Ui::kInk : Ui::kCyan);
        p.drawPath(Ui::chamfer(chip.x(), chip.y(), chip.width(), chip.height(), 5));
        Ui::txt(p, e->builtin ? QStringLiteral("BUILTIN // 内置") : QStringLiteral("CUSTOM // 导入"), chip.center().x(),
                chip.center().y(), 10, e->builtin ? Ui::kGold : Ui::kInk, QStringLiteral("Consolas"), 700, Qt::AlignCenter, 0.4);
    }
    // file path under chip area, elided
    {
        const QFontMetricsF fmP(Ui::fontOf(QStringLiteral("Consolas"), 10, 500));
        const QString pathText = e->builtin ? QStringLiteral("chart: assets/chart.json · mv: data/mv_av.mp4")
                                            : QStringLiteral("dir: ") + e->dir;
        Ui::txt(p, fmP.elidedText(pathText, Qt::ElideMiddle, dw), dx, L.poster.y() + 152 >= L.poster.bottom() - 6 ? L.poster.bottom() - 8 : L.poster.y() + 152,
                10, Ui::kDim, QStringLiteral("Consolas"), 500);
    }

    // stat cells
    const double sy = L.poster.bottom() + 28.0;
    const double cellW = (L.right.width() - 40.0) / 4.0;
    struct Cell { QString code; QString value; QString sub; };
    const ScoreRecord *bestStd = nullptr, *bestHard = nullptr;
    ScoreRecord bsTmp, bhTmp;
    if (m_board) {
        if (m_board->best(e->id, QStringLiteral("standard"), &bsTmp)) bestStd = &bsTmp;
        if (m_board->best(e->id, QStringLiteral("hard"), &bhTmp)) bestHard = &bhTmp;
    }
    const Cell cells[4] = {
        {QStringLiteral("BPM"), QString::number(static_cast<int>(e->bpm + 0.5)), QStringLiteral("BEATS / MIN")},
        {QStringLiteral("DURATION"), mmss(e->duration), QStringLiteral("时长")},
        {QStringLiteral("STANDARD // 标准"), QString::number(e->standardCount) + QStringLiteral(" 键"),
         bestStd ? QStringLiteral("最佳 ") + Ui::fmtScore(bestStd->score) + QStringLiteral(" · ") + bestStd->rank + QStringLiteral(" · ") + bestStd->player
                 : QStringLiteral("暂无成绩")},
        {QStringLiteral("HARD // 困难"), QString::number(e->hardCount) + QStringLiteral(" 键"),
         bestHard ? QStringLiteral("最佳 ") + Ui::fmtScore(bestHard->score) + QStringLiteral(" · ") + bestHard->rank + QStringLiteral(" · ") + bestHard->player
                  : QStringLiteral("暂无成绩")},
    };
    for (int i = 0; i < 4; ++i) {
        const double x = L.right.x() + 20.0 + i * cellW;
        p.setPen(QPen(QColor(10, 13, 12, 26), 1.0));
        p.drawLine(QPointF(x, sy), QPointF(x + cellW - 14, sy));
        Ui::txt(p, cells[i].code, x, sy + 22, 10, Ui::kDim, QStringLiteral("Consolas"), 700, Qt::AlignLeft | Qt::AlignBaseline, 0.3);
        Ui::txt(p, cells[i].value, x, sy + 56, 25, Ui::kInk, QStringLiteral("Bahnschrift"), 900);
        const QFontMetricsF fmC(Ui::fontOf(QStringLiteral("Microsoft YaHei UI"), 10.5, 600));
        Ui::txt(p, fmC.elidedText(cells[i].sub, Qt::ElideRight, cellW - 20), x, sy + 78, 10.5, Ui::kDim,
                QStringLiteral("Microsoft YaHei UI"), 600);
    }

    // info strip above buttons
    p.setPen(QPen(QColor(10, 13, 12, 26), 1.0));
    p.drawLine(QPointF(L.right.x() + 20, L.btnImport.top() - 18), QPointF(L.right.right() - 20, L.btnImport.top() - 18));
    Ui::txt(p, QStringLiteral("IMPORT 文件夹需含 chart.json；可选 song.json（标题 / 作者 / BPM）、poster.jpg、mv.mp4"),
            L.right.x() + 22, L.btnImport.top() - 30, 10.5, Ui::kDim, QStringLiteral("Microsoft YaHei UI"), 500);
    Ui::txt(p, QStringLiteral("PLAYLIST // %1 TRACKS").arg(m_songs.size()), L.left.x() + 14, L.left.bottom() - 62, 9.5,
            Ui::kDim, QStringLiteral("Consolas"), 600, Qt::AlignLeft | Qt::AlignBaseline, 0.3);
    Ui::txt(p, QStringLiteral("ENDFIELD RHYTHM v1.2.7"), W - 24, H - 10, 10, Ui::kDim, QStringLiteral("Consolas"), 500,
            Qt::AlignRight | Qt::AlignBaseline, 0.4);
}