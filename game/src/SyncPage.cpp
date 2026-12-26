#include "SyncPage.h"

#include "UiStyle.h"

#include "ElaPushButton.h"
#include "ElaText.h"
#include "ElaToggleSwitch.h"

#include <QFontMetricsF>
#include <QPainter>
#include <QSignalBlocker>
#include <algorithm>

namespace {

struct SyncLayout {
    QRectF card[3];
    QRectF infoLine;
    QRectF toggle;
    QRectF syncBtn, testBtn, reloadBtn;
    QRectF pending, history;
    QRectF note;
};

SyncLayout computeSync(const QSize &sz)
{
    SyncLayout L;
    const double W = std::max(960, sz.width());
    const double H = std::max(600, sz.height());
    const double gap = 16.0, top = 56.0;
    const double cw = (W - 48.0 - 2 * gap) / 3.0;
    for (int i = 0; i < 3; ++i) L.card[i] = QRectF(24.0 + i * (cw + gap), top, cw, 92.0);
    L.infoLine = QRectF(24.0, 158.0, W - 48.0, 24.0);
    const double rowY = 190.0;
    L.toggle = QRectF(24.0, rowY, L.syncBtn.x() - 12.0 - 24.0, 46.0);
    const double bh = 40.0;
    L.reloadBtn = QRectF(W - 24.0 - 150.0, rowY + 3.0, 150.0, bh);
    L.testBtn = QRectF(L.reloadBtn.x() - 12.0 - 180.0, rowY + 3.0, 180.0, bh);
    L.syncBtn = QRectF(L.testBtn.x() - 12.0 - 210.0, rowY + 3.0, 210.0, bh);
    const double listsTop = rowY + 46.0 + 12.0;
    const double listsBottom = H - 46.0;
    const double lw = (W - 48.0 - gap) * 0.44;
    L.pending = QRectF(24.0, listsTop, lw, listsBottom - listsTop);
    L.history = QRectF(L.pending.right() + gap, listsTop, W - 24.0 - (L.pending.right() + gap), listsBottom - listsTop);
    L.note = QRectF(24.0, H - 40.0, W - 48.0, 24.0);
    return L;
}

QString fmtScore(double v)
{
    const long long n = static_cast<long long>(std::floor(v + 0.5));
    QString d = QString::number(n);
    for (int i = d.size() - 3; i > 0; i -= 3) d.insert(i, QLatin1Char(','));
    return d;
}

} // namespace

SyncPage::SyncPage(SyncService *service, const QString &playerName, QWidget *parent)
    : QWidget(parent), m_svc(service), m_playerName(playerName)
{
    setObjectName(QStringLiteral("SyncPage"));
    setFocusPolicy(Qt::StrongFocus);
    setMinimumSize(960, 600);

    m_switch = new ElaToggleSwitch(this);
    m_switch->setIsToggled(m_svc ? m_svc->enabled() : true);

    auto mkBtn = [this](const QString &t, const QColor &bg, const QColor &fg) {
        auto *b = new ElaPushButton(t, this);
        b->setIsAccent(false);
        b->setLightDefaultColor(bg);
        b->setLightHoverColor(bg.lighter(112));
        b->setLightPressColor(bg.darker(110));
        b->setLightTextColor(fg);
        return b;
    };
    m_syncBtn = mkBtn(QStringLiteral("SYNC NOW  //  立即同步"), Ui::kGold, Ui::kInk);
    m_testBtn = mkBtn(QStringLiteral("TEST PUSH  //  测试推送"), Ui::kInk, QColor(240, 244, 238));
    m_reloadBtn = mkBtn(QStringLiteral("RELOAD  //  重读队列"), QColor(255, 255, 252), Ui::kInk);

    m_note = new ElaText(QStringLiteral("// 同步通道：PluginLink（STE_PLUGIN_PORT）→ 宿主 notify 权限 → 灵动岛胶囊；未随宿主启动时成绩进本地队列，握手后自动补推。"),
                         11, this);
    m_note->setStyleSheet(QStringLiteral("color:#6E7A70;background:transparent;"));

    connect(m_switch, &ElaToggleSwitch::toggled, this, [this](bool on) {
        if (m_svc) m_svc->setEnabled(on);
        emit syncEnabledChanged(on);
        setNote(on ? QStringLiteral("已开启：新成绩入队并在宿主在线时推送。") : QStringLiteral("已关闭：成绩只留在本机排行榜，不再推送。"));
    });
    connect(m_syncBtn, &QPushButton::clicked, this, [this] {
        if (!m_svc) return;
        if (!m_svc->enabled()) { setNote(QStringLiteral("同步已关闭：先在左侧打开开关。"), true); return; }
        if (!m_svc->hostConnected()) {
            setNote(m_svc->isPluginLaunched() ? QStringLiteral("宿主通道已启动但还没握手完成，稍后再试（队列保留 %1 条）。").arg(m_svc->pendingCount())
                                              : QStringLiteral("当前是独立运行（未随星集控被控端启动），无法推送；队列保留 %1 条。").arg(m_svc->pendingCount()),
                     true);
            update();
            return;
        }
        const int n = m_svc->flush();
        if (n > 0) setNote(QStringLiteral("已推送 %1 条到星集控灵动岛。").arg(n));
        else setNote(m_svc->pendingCount() == 0 ? QStringLiteral("没有待同步的成绩，队列是空的。")
                                                : QStringLiteral("推送未成功，队列保留 %1 条。").arg(m_svc->pendingCount()), n == 0);
        update();
    });
    connect(m_testBtn, &QPushButton::clicked, this, [this] {
        if (!m_svc) return;
        m_svc->enqueueTest(m_playerName);
        if (m_svc->pendingCount() == 0) setNote(QStringLiteral("测试通知已推送：看一下星集控灵动岛。"));
        else setNote(QStringLiteral("测试通知已入队（待同步 %1 条）：宿主在线后自动推送。").arg(m_svc->pendingCount()));
        update();
    });
    connect(m_reloadBtn, &QPushButton::clicked, this, [this] {
        if (m_svc) m_svc->reload();
        setNote(QStringLiteral("已从 sync.json 重新读取待同步队列与历史。"));
        update();
    });
    if (m_svc) connect(m_svc, &SyncService::changed, this, [this] { update(); });
}

void SyncPage::setEnabledState(bool on)
{
    if (!m_switch) return;
    const QSignalBlocker b(m_switch);
    m_switch->setIsToggled(on);
    update();
}

void SyncPage::setNote(const QString &text, bool error)
{
    if (!m_note) return;
    m_note->setText(text);
    m_note->setStyleSheet(error ? QStringLiteral("color:#C2471B;background:transparent;font-weight:600;")
                                : QStringLiteral("color:#4D7A00;background:transparent;font-weight:600;"));
}

void SyncPage::resizeEvent(QResizeEvent *event)
{
    QWidget::resizeEvent(event);
    const SyncLayout L = computeSync(size());
    m_switch->setGeometry(static_cast<int>(L.toggle.x() + 228.0), static_cast<int>(L.toggle.y() + 7.0), 60, 32);
    m_syncBtn->setGeometry(L.syncBtn.toRect());
    m_testBtn->setGeometry(L.testBtn.toRect());
    m_reloadBtn->setGeometry(L.reloadBtn.toRect());
    m_note->setGeometry(L.note.toRect());
}

void SyncPage::paintEvent(QPaintEvent *event)
{
    Q_UNUSED(event);
    QPainter p(this);
    p.setRenderHint(QPainter::Antialiasing, true);
    p.setRenderHint(QPainter::TextAntialiasing, true);
    const double W = width(), H = height();
    const SyncLayout L = computeSync(size());
    const bool connected = m_svc && m_svc->hostConnected();
    const bool launched = m_svc && m_svc->isPluginLaunched();
    const int pending = m_svc ? m_svc->pendingCount() : 0;

    Ui::paperBg(p, W, H);
    Ui::headerBar(p, W, QStringLiteral("SYNC // 同步星集控"),
                  QStringLiteral("HOST BRIDGE  ·  PORT %1").arg((m_svc && !m_svc->statusJson().value(QStringLiteral("port")).toString().isEmpty())
                                                                    ? m_svc->statusJson().value(QStringLiteral("port")).toString()
                                                                    : QStringLiteral("—")));

    // 状态三卡
    struct CardData { QString code; QString value; QString sub; QColor vc; };
    const CardData cards[3] = {
        {QStringLiteral("HOST CHANNEL // 宿主通道"),
         connected ? QStringLiteral("已连接") : (launched ? QStringLiteral("等待握手") : QStringLiteral("未随宿主启动")),
         connected ? QStringLiteral("PluginLink 握手成功 · notify 可推送")
                   : (launched ? QStringLiteral("STE_PLUGIN_PORT 已存在，等待 welcome")
                               : QStringLiteral("独立运行：不连宿主，成绩只入本地队列")),
         connected ? QColor(77, 122, 0) : (launched ? Ui::kInk : Ui::kDim)},
        {QStringLiteral("PENDING QUEUE // 待同步"),
         QStringLiteral("%1 条").arg(pending),
         pending > 0 ? QStringLiteral("成绩已落 sync.json，宿主在线后补推") : QStringLiteral("队列为空 · 没有积压"),
         pending > 0 ? Ui::kOrange : QColor(77, 122, 0)},
        {QStringLiteral("LAST SYNC // 最近同步"),
         m_svc ? LeaderboardStore::formatTime(m_svc->lastSyncAt()) : QStringLiteral("—"),
         QStringLiteral("宿主 notify → 灵动岛胶囊 · from=game"),
         Ui::kInk},
    };
    for (int i = 0; i < 3; ++i) {
        const QRectF &c = L.card[i];
        p.setPen(QPen(Ui::kInk, 2.0));
        p.setBrush(Ui::kCard);
        p.drawPath(Ui::chamfer(c.x(), c.y(), c.width(), c.height(), 12));
        p.setPen(Qt::NoPen);
        p.setBrush(i == 0 && connected ? Ui::kGold : Ui::kInk);
        p.drawRect(QRectF(c.x() + 2, c.y() + 2, 6, c.height() - 4));
        Ui::txt(p, cards[i].code, c.x() + 22, c.y() + 26, 10, Ui::kDim, QStringLiteral("Consolas"), 700,
                Qt::AlignLeft | Qt::AlignBaseline, 0.4);
        const QFontMetricsF fmV(Ui::fontOf(QStringLiteral("Microsoft YaHei UI"), 26, 900));
        Ui::txt(p, fmV.elidedText(cards[i].value, Qt::ElideRight, c.width() - 44), c.x() + 22, c.y() + 60, 26, cards[i].vc,
                QStringLiteral("Microsoft YaHei UI"), 900);
        const QFontMetricsF fmS(Ui::fontOf(QStringLiteral("Microsoft YaHei UI"), 10.5, 500));
        Ui::txt(p, fmS.elidedText(cards[i].sub, Qt::ElideRight, c.width() - 44), c.x() + 22, c.y() + 80, 10.5, Ui::kDim,
                QStringLiteral("Microsoft YaHei UI"), 500);
    }

    // 开关行
    p.setPen(QPen(Ui::kInk, 2.0));
    p.setBrush(Ui::kCard);
    p.drawPath(Ui::chamfer(L.toggle.x(), L.toggle.y(), L.toggle.width(), L.toggle.height(), 10));
    Ui::txt(p, QStringLiteral("同步开关  SYNC ENABLED"), L.toggle.x() + 18, L.toggle.center().y() + 5, 13.5, Ui::kInk,
            QStringLiteral("Microsoft YaHei UI"), 800);
    const bool on = m_switch->getIsToggled();
    Ui::txt(p, on ? QStringLiteral("ON") : QStringLiteral("OFF"), L.toggle.x() + 300, L.toggle.center().y() + 5, 12,
            on ? Ui::kInk : Ui::kDim, QStringLiteral("Consolas"), 700);

    // 列表两栏
    auto drawListPanel = [&](const QRectF &pn, const QString &title, int count, bool empty, const QString &emptyText) {
        p.setPen(QPen(Ui::kInk, 2.0));
        p.setBrush(Ui::kCard);
        p.drawPath(Ui::chamfer(pn.x(), pn.y(), pn.width(), pn.height(), 12));
        p.setPen(Qt::NoPen);
        p.setBrush(Ui::kInk);
        const QRectF hd(pn.x() + 2, pn.y() + 2, pn.width() - 4, 36);
        p.drawPath(Ui::chamfer(hd.x(), hd.y(), hd.width(), hd.height(), 10));
        Ui::txt(p, title, hd.x() + 16, hd.center().y() + 4, 11.5, Ui::kGold, QStringLiteral("Consolas"), 700,
                Qt::AlignLeft | Qt::AlignBaseline, 0.4);
        Ui::txt(p, QStringLiteral("%1").arg(count), hd.right() - 16, hd.center().y() + 4, 12, Ui::kGold,
                QStringLiteral("Bahnschrift"), 800, Qt::AlignRight | Qt::AlignBaseline);
        if (empty) {
            Ui::txt(p, emptyText, pn.center().x(), pn.center().y() + 14, 12, Ui::kDim, QStringLiteral("Microsoft YaHei UI"), 600,
                    Qt::AlignCenter);
        }
    };
    drawListPanel(L.pending, QStringLiteral("PENDING QUEUE // 待同步队列"), pending, pending == 0,
                  QStringLiteral("// 队列为空 — 没有积压的成绩"));
    const int histCount = m_svc ? static_cast<int>(m_svc->history().size()) : 0;
    drawListPanel(L.history, QStringLiteral("RECENT SYNC // 最近同步记录"), histCount, histCount == 0,
                  QStringLiteral("// 还没有同步记录 — 手动游玩一局或点 TEST PUSH"));

    // 待同步行
    if (m_svc && pending > 0) {
        const double top = L.pending.y() + 46.0;
        const double rowH = 46.0;
        const int maxRows = std::max(1, static_cast<int>((L.pending.bottom() - 8.0 - top) / rowH));
        const QVector<ScoreRecord> &q = m_svc->pending();
        const int shown = std::min(maxRows, static_cast<int>(q.size()));
        for (int i = 0; i < shown; ++i) {
            const ScoreRecord &r = q[i];
            const double y = top + i * rowH;
            if (i > 0) {
                p.setPen(QPen(QColor(10, 13, 12, 26), 1.0));
                p.drawLine(QPointF(L.pending.x() + 16, y), QPointF(L.pending.right() - 16, y));
            }
            const bool isTest = r.songId == QStringLiteral("_test");
            const QString t = isTest ? QStringLiteral("TEST PUSH · 互通测试") : r.songTitle;
            const QFontMetricsF fmT(Ui::fontOf(QStringLiteral("Microsoft YaHei UI"), 12.5, 800));
            Ui::txt(p, fmT.elidedText(t, Qt::ElideRight, L.pending.width() - 190), L.pending.x() + 16, y + 20, 12.5, Ui::kInk,
                    QStringLiteral("Microsoft YaHei UI"), 800);
            Ui::txt(p, fmtScore(r.score), L.pending.right() - 16, y + 21, 14, Ui::kInk, QStringLiteral("Bahnschrift"), 900,
                    Qt::AlignRight | Qt::AlignBaseline);
            Ui::txt(p, QStringLiteral("%1 · %2 · %3").arg(r.player, r.diff == QStringLiteral("hard") ? QStringLiteral("HARD") : QStringLiteral("STANDARD"), r.rank),
                    L.pending.x() + 16, y + 38, 10.5, Ui::kDim, QStringLiteral("Microsoft YaHei UI"), 600);
        }
    }
    // 历史行
    if (m_svc && histCount > 0) {
        const double top = L.history.y() + 46.0;
        const double rowH = 46.0;
        const int maxRows = std::max(1, static_cast<int>((L.history.bottom() - 8.0 - top) / rowH));
        const QVector<SyncEvent> &h = m_svc->history();
        const int shown = std::min(maxRows, histCount);
        for (int i = 0; i < shown; ++i) {
            const SyncEvent &e = h[i];
            const double y = top + i * rowH;
            if (i > 0) {
                p.setPen(QPen(QColor(10, 13, 12, 26), 1.0));
                p.drawLine(QPointF(L.history.x() + 16, y), QPointF(L.history.right() - 16, y));
            }
            p.setPen(Qt::NoPen);
            p.setBrush(e.delivered ? QColor(77, 122, 0) : Ui::kOrange);
            p.drawEllipse(QPointF(L.history.x() + 22, y + 19), 4, 4);
            const QFontMetricsF fmT(Ui::fontOf(QStringLiteral("Microsoft YaHei UI"), 12.5, 800));
            Ui::txt(p, fmT.elidedText(e.title, Qt::ElideRight, L.history.width() - 180), L.history.x() + 36, y + 19, 12.5, Ui::kInk,
                    QStringLiteral("Microsoft YaHei UI"), 800);
            Ui::txt(p, LeaderboardStore::formatTime(e.atMs), L.history.right() - 16, y + 19, 10.5, Ui::kDim,
                    QStringLiteral("Consolas"), 500, Qt::AlignRight | Qt::AlignBaseline);
            const QFontMetricsF fmC(Ui::fontOf(QStringLiteral("Microsoft YaHei UI"), 10.5, 500));
            Ui::txt(p, fmC.elidedText(e.content, Qt::ElideRight, L.history.width() - 52), L.history.x() + 36, y + 37, 10.5, Ui::kDim,
                    QStringLiteral("Microsoft YaHei UI"), 500);
        }
    }
    Ui::txt(p, QStringLiteral("ENDFIELD RHYTHM v1.2.7  //  sync.json"), W - 24, H - 10, 10, Ui::kDim,
            QStringLiteral("Consolas"), 500, Qt::AlignRight | Qt::AlignBaseline, 0.4);
}