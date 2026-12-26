#include "LeaderboardPage.h"

#include "UiStyle.h"

#include "ElaComboBox.h"
#include "ElaListView.h"
#include "ElaPushButton.h"
#include "ElaText.h"

#include <QFontMetricsF>
#include <QPainter>
#include <QPainterPath>
#include <QSignalBlocker>
#include <algorithm>

namespace {

struct RankLayout {
    QRectF panel, view;
    double songLabelX = 24, diffLabelX = 360;
    QRectF songBox, diffBox, clearBtn, note;
};

RankLayout computeRank(const QSize &sz)
{
    RankLayout L;
    const double W = std::max(960, sz.width());
    const double H = std::max(600, sz.height());
    L.songLabelX = 84;
    L.songBox = QRectF(84, 56, 300, 36);
    L.diffLabelX = L.songBox.right() + 20;
    L.diffBox = QRectF(L.songBox.right() + 84, 56, 190, 36);
    L.clearBtn = QRectF(W - 24 - 180, 56, 180, 36);
    L.panel = QRectF(24, 108, W - 48, H - 108 - 44);
    L.view = QRectF(L.panel.x() + 4, L.panel.y() + 44, L.panel.width() - 8, L.panel.height() - 52);
    L.note = QRectF(24, H - 42, W - 48, 26);
    return L;
}

} // namespace

void RankListModel::setRows(const QVector<ScoreRecord> &rows)
{
    beginResetModel();
    m_rows = rows;
    endResetModel();
}

int RankListModel::rowCount(const QModelIndex &parent) const
{
    return parent.isValid() ? 0 : m_rows.size();
}

QVariant RankListModel::data(const QModelIndex &index, int role) const
{
    if (!index.isValid() || index.row() < 0 || index.row() >= m_rows.size()) return QVariant();
    const ScoreRecord &r = m_rows[index.row()];
    switch (role) {
    case PlayerRole: return r.player;
    case ScoreRole: return r.score;
    case AccRole: return r.accuracy;
    case GradeRole: return r.rank;
    case ComboRole: return r.maxCombo;
    case TimeRole: return LeaderboardStore::formatTime(r.atMs);
    case PerfectRole: return r.perfect;
    case GoodRole: return r.good;
    case MissRole: return r.miss;
    case RankNoRole: return index.row() + 1;
    default: return QVariant();
    }
}

void RankDelegate::paint(QPainter *p, const QStyleOptionViewItem &opt, const QModelIndex &idx) const
{
    p->save();
    p->setRenderHint(QPainter::Antialiasing, true);
    p->setRenderHint(QPainter::TextAntialiasing, true);
    const QRectF r = opt.rect.adjusted(4, 2, -4, -2);
    const int row = idx.row();
    const int no = idx.data(RankListModel::RankNoRole).toInt();
    const bool top = row < 3;
    const QColor bg = row == 0 ? QColor(228, 255, 63) : (top ? QColor(250, 252, 240) : (row % 2 ? QColor(250, 251, 246) : QColor(255, 255, 252)));
    p->setPen(Qt::NoPen);
    p->setBrush(bg);
    p->drawPath(Ui::chamfer(r.x(), r.y(), r.width(), r.height(), 6));
    if (row == 0) {
        p->setBrush(Ui::kInk);
        p->drawRect(QRectF(r.x(), r.y() + 6, 4, r.height() - 12));
    }

    const double x0 = r.x(), w = r.width();
    const double cy = r.center().y();
    auto colX = [&](double f) { return x0 + w * f; };
    // # 排名
    Ui::txt(*p, QStringLiteral("%1").arg(no, 2, 10, QLatin1Char('0')), colX(0.03), cy, 15, row == 0 ? Ui::kInk : Ui::kDim,
            QStringLiteral("Bahnschrift"), 900, Qt::AlignCenter);
    // 玩家
    const QFontMetricsF fmP(Ui::fontOf(QStringLiteral("Microsoft YaHei UI"), 14, 800));
    Ui::txt(*p, fmP.elidedText(idx.data(RankListModel::PlayerRole).toString(), Qt::ElideRight, w * 0.20), colX(0.065), cy, 14,
            Ui::kInk, QStringLiteral("Microsoft YaHei UI"), 800);
    // 分数
    Ui::txt(*p, Ui::fmtScore(idx.data(RankListModel::ScoreRole).toDouble()), colX(0.50), cy, 19, Ui::kInk,
            QStringLiteral("Bahnschrift"), 900, Qt::AlignRight, 0.4);
    // 准确率
    Ui::txt(*p, QStringLiteral("%1%").arg(idx.data(RankListModel::AccRole).toDouble(), 0, 'f', 2), colX(0.615), cy, 13,
            QColor(28, 37, 33), QStringLiteral("Consolas"), 700, Qt::AlignRight);
    // 评级
    const QString grade = idx.data(RankListModel::GradeRole).toString();
    const QColor gc = Ui::rankColor(grade);
    // 第 1 名是金底，S/金评级会糊在同色底上——金底行一律用墨色评级。
    const QColor gradeInk = (row == 0 && gc.lightness() > 140) ? Ui::kInk : gc;
    Ui::txt(*p, grade, colX(0.675), cy, grade == QStringLiteral("φ") ? 24 : 20, gradeInk,
            grade == QStringLiteral("φ") ? QStringLiteral("Times New Roman") : QStringLiteral("Bahnschrift"), 900, Qt::AlignCenter);
    // 连击
    Ui::txt(*p, QString::number(idx.data(RankListModel::ComboRole).toInt()), colX(0.80), cy, 14, Ui::kInk,
            QStringLiteral("Bahnschrift"), 700, Qt::AlignRight);
    // 时间
    Ui::txt(*p, idx.data(RankListModel::TimeRole).toString(), colX(0.995), cy, 11, Ui::kDim,
            QStringLiteral("Consolas"), 500, Qt::AlignRight);
    p->restore();
    Q_UNUSED(opt);
}

QSize RankDelegate::sizeHint(const QStyleOptionViewItem &opt, const QModelIndex &idx) const
{
    Q_UNUSED(opt);
    Q_UNUSED(idx);
    return QSize(600, 44);
}

LeaderboardPage::LeaderboardPage(QWidget *parent) : QWidget(parent)
{
    setObjectName(QStringLiteral("LeaderboardPage"));
    setFocusPolicy(Qt::StrongFocus);
    setMinimumSize(960, 600);

    m_songBox = new ElaComboBox(this);
    m_songBox->setFixedHeight(36);
    m_diffBox = new ElaComboBox(this);
    m_diffBox->addItem(QStringLiteral("STANDARD  //  标准"));
    m_diffBox->addItem(QStringLiteral("HARD  //  困难"));
    m_diffBox->setFixedHeight(36);

    m_clearBtn = new ElaPushButton(QStringLiteral("CLEAR  //  清空本组记录"), this);
    m_clearBtn->setIsAccent(false);
    m_clearBtn->setLightDefaultColor(Ui::kOrange);
    m_clearBtn->setLightHoverColor(QColor(240, 126, 60));
    m_clearBtn->setLightPressColor(QColor(194, 84, 24));
    m_clearBtn->setLightTextColor(QColor(255, 250, 244));

    m_model = new RankListModel(this);
    m_list = new ElaListView(this);
    m_list->setModel(m_model);
    m_list->setItemDelegate(new RankDelegate(m_list));
    m_list->setIsTransparent(false);
    m_list->setStyleSheet(QStringLiteral("QListView{background:#FFFFFC;border:none;outline:none;}"));
    m_list->setVerticalScrollMode(QAbstractItemView::ScrollPerPixel);
    m_list->setHorizontalScrollBarPolicy(Qt::ScrollBarAlwaysOff);
    m_list->setSelectionMode(QAbstractItemView::NoSelection);
    m_list->setEditTriggers(QAbstractItemView::NoEditTriggers);
    m_list->setFocusPolicy(Qt::NoFocus);

    m_note = new ElaText(QString(), 11, this);
    m_note->setStyleSheet(QStringLiteral("color:#6E7A70;background:transparent;"));

    connect(m_songBox, QOverload<int>::of(&QComboBox::currentIndexChanged), this, [this](int) { refresh(); });
    connect(m_diffBox, QOverload<int>::of(&QComboBox::currentIndexChanged), this, [this](int) { refresh(); });
    connect(m_clearBtn, &QPushButton::clicked, this, [this] {
        if (!m_board) return;
        const QString sid = currentSongId();
        if (sid.isEmpty()) return;
        m_board->clearGroup(sid, currentDiff());
        refresh();
        emit recordCleared();
    });
}

QString LeaderboardPage::currentSongId() const
{
    if (!m_songBox || m_songBox->currentIndex() < 0) return QString();
    return m_songBox->currentData().toString();
}

QString LeaderboardPage::currentDiff() const
{
    return (m_diffBox && m_diffBox->currentIndex() == 1) ? QStringLiteral("hard") : QStringLiteral("standard");
}

void LeaderboardPage::reload(const QVector<SongEntry> &songs)
{
    const QString keepId = currentSongId();
    const int keepDiff = m_diffBox->currentIndex() < 0 ? 0 : m_diffBox->currentIndex();
    {
        const QSignalBlocker b1(m_songBox), b2(m_diffBox);
        m_songBox->clear();
        for (const SongEntry &s : songs)
            m_songBox->addItem(QStringLiteral("%1  ·  %2").arg(s.title, s.builtin ? QStringLiteral("内置") : QStringLiteral("导入")), s.id);
        int row = 0;
        for (int i = 0; i < m_songBox->count(); ++i) {
            if (m_songBox->itemData(i).toString() == keepId) { row = i; break; }
        }
        if (m_songBox->count() > 0) m_songBox->setCurrentIndex(row);
        m_diffBox->setCurrentIndex(keepDiff);
    }
    refresh();
}

void LeaderboardPage::setFilter(const QString &songId, const QString &diff)
{
    {
        const QSignalBlocker b1(m_songBox), b2(m_diffBox);
        for (int i = 0; i < m_songBox->count(); ++i) {
            if (m_songBox->itemData(i).toString() == songId) { m_songBox->setCurrentIndex(i); break; }
        }
        m_diffBox->setCurrentIndex(diff == QStringLiteral("hard") ? 1 : 0);
    }
    refresh();
}

void LeaderboardPage::refresh()
{
    const QString sid = currentSongId();
    const QString diff = currentDiff();
    QVector<ScoreRecord> rows;
    if (m_board && !sid.isEmpty()) rows = m_board->top(sid, diff, LeaderboardStore::kKeepPerGroup);
    m_model->setRows(rows);
    if (!m_note) return;
    if (rows.isEmpty()) {
        m_note->setText(QStringLiteral("NO RECORDS // 本组暂无成绩：在主界面或曲库中心手动游玩一局即上榜（AUTOPLAY 演示不计入）。"));
    } else {
        const ScoreRecord &b = rows.first();
        m_note->setText(QStringLiteral("BEST // %1 · %2 · %3% · 最大连击 %4 · 共 %5 条记录")
                            .arg(b.player, Ui::fmtScore(b.score))
                            .arg(b.accuracy, 0, 'f', 2)
                            .arg(b.maxCombo)
                            .arg(rows.size()));
    }
    update();
}

void LeaderboardPage::resizeEvent(QResizeEvent *event)
{
    QWidget::resizeEvent(event);
    const RankLayout L = computeRank(size());
    m_songBox->setGeometry(L.songBox.toRect());
    m_diffBox->setGeometry(L.diffBox.toRect());
    m_clearBtn->setGeometry(L.clearBtn.toRect());
    m_list->setGeometry(L.view.toRect());
    m_note->setGeometry(L.note.toRect());
}

void LeaderboardPage::paintEvent(QPaintEvent *event)
{
    Q_UNUSED(event);
    QPainter p(this);
    p.setRenderHint(QPainter::Antialiasing, true);
    p.setRenderHint(QPainter::TextAntialiasing, true);
    const double W = width(), H = height();
    const RankLayout L = computeRank(size());

    Ui::paperBg(p, W, H);
    const int total = m_board ? m_board->totalCount() : 0;
    Ui::headerBar(p, W, QStringLiteral("LEADERBOARD // 排行榜"),
                  QStringLiteral("LOCAL TOP 50  ·  TOTAL %1").arg(total));

    Ui::txt(p, QStringLiteral("曲目"), 24, 79, 11.5, Ui::kInk, QStringLiteral("Microsoft YaHei UI"), 700);
    Ui::txt(p, QStringLiteral("难度"), L.diffLabelX, 79, 11.5, Ui::kInk, QStringLiteral("Microsoft YaHei UI"), 700);

    // panel
    p.setPen(QPen(Ui::kInk, 2.0));
    p.setBrush(Ui::kCard);
    p.drawPath(Ui::chamfer(L.panel.x(), L.panel.y(), L.panel.width(), L.panel.height(), 14));
    // table header strip
    const QRectF hdr(L.panel.x() + 2, L.panel.y() + 2, L.panel.width() - 4, 40);
    p.setPen(Qt::NoPen);
    p.setBrush(Ui::kInk);
    p.drawPath(Ui::chamfer(hdr.x(), hdr.y(), hdr.width(), hdr.height(), 12));
    const double hx = L.view.x(), hw = L.view.width();
    auto cxp = [&](double f) { return hx + hw * f; };
    const double hy = hdr.center().y();
    const QColor hc = Ui::kGold;
    const QString hf = QStringLiteral("Consolas");
    Ui::txt(p, QStringLiteral("#"), cxp(0.03), hy, 10, hc, hf, 700, Qt::AlignCenter, 0.6);
    Ui::txt(p, QStringLiteral("PLAYER // 玩家"), cxp(0.065), hy, 10, hc, hf, 700, Qt::AlignLeft | Qt::AlignVCenter, 0.6);
    Ui::txt(p, QStringLiteral("SCORE // 分数"), cxp(0.50), hy, 10, hc, hf, 700, Qt::AlignRight, 0.6);
    Ui::txt(p, QStringLiteral("ACCURACY // 准确率"), cxp(0.615), hy, 10, hc, hf, 700, Qt::AlignRight, 0.6);
    Ui::txt(p, QStringLiteral("GRADE"), cxp(0.675), hy, 10, hc, hf, 700, Qt::AlignCenter, 0.6);
    Ui::txt(p, QStringLiteral("MAX COMBO"), cxp(0.80), hy, 10, hc, hf, 700, Qt::AlignRight, 0.6);
    Ui::txt(p, QStringLiteral("DATE // 达成时间"), cxp(0.995), hy, 10, hc, hf, 700, Qt::AlignRight, 0.6);

    if (m_model->rowCount() == 0) {
        Ui::txt(p, QStringLiteral("// 暂无成绩记录"), L.panel.center().x(), L.panel.center().y() - 6, 18, Ui::kDim,
                QStringLiteral("Microsoft YaHei UI"), 800, Qt::AlignCenter);
    }
    Ui::txt(p, QStringLiteral("ENDFIELD RHYTHM v1.2.7  //  leaderboard.json"), W - 24, H - 12, 10, Ui::kDim,
            QStringLiteral("Consolas"), 500, Qt::AlignRight | Qt::AlignBaseline, 0.3);
}