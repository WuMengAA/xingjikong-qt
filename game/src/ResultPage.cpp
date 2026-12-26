#include "ResultPage.h"

#include "SongCatalog.h"
#include "ElaPushButton.h"

#include <QFontMetricsF>
#include <QKeyEvent>
#include <QPainter>
#include <QPainterPath>
#include <algorithm>
#include <cmath>

namespace {
const QColor kInk(10, 13, 12);
const QColor kGold(228, 255, 63);
const QColor kPaper(243, 245, 239);
const QColor kCyan(68, 190, 214);
const QColor kOrange(230, 110, 40);
const QColor kDim(110, 122, 112);

QFont fontOf(const QString &family, double px, int weight, double spacing = 0.0)
{
    QFont f(family);
    f.setPixelSize(std::max(6, static_cast<int>(std::lround(px))));
    f.setWeight(static_cast<QFont::Weight>(weight));
    if (spacing != 0.0) f.setLetterSpacing(QFont::AbsoluteSpacing, spacing);
    return f;
}

void txt(QPainter &p, const QString &s, double x, double y, double px, const QColor &c,
         const QString &fam, int weight, int align = Qt::AlignLeft | Qt::AlignBaseline, double spacing = 0.0)
{
    p.setFont(fontOf(fam, px, weight, spacing));
    p.setPen(c);
    const QFontMetricsF fm(p.font());
    double tx = x;
    double ty = y;
    const double w = fm.horizontalAdvance(s);
    if (align & Qt::AlignHCenter) tx = x - w / 2.0;
    else if (align & Qt::AlignRight) tx = x - w;
    if ((align & Qt::AlignVCenter) && !(align & Qt::AlignBaseline))
        ty = y + (fm.ascent() - fm.descent()) / 2.0;
    p.drawText(QPointF(tx, ty), s);
}

QPainterPath chamfer(double x, double y, double w, double h, double c)
{
    QPainterPath path;
    path.moveTo(x + c, y);
    path.lineTo(x + w - c, y);
    path.lineTo(x + w, y + c);
    path.lineTo(x + w, y + h - c);
    path.lineTo(x + w - c, y + h);
    path.lineTo(x + c, y + h);
    path.lineTo(x, y + h - c);
    path.lineTo(x, y + c);
    path.closeSubpath();
    return path;
}

QString commaScore(double s)
{
    const long long v = static_cast<long long>(std::floor(s + 0.5));
    QString d = QString::number(v);
    for (int i = d.size() - 3; i > 0; i -= 3) d.insert(i, QLatin1Char(','));
    return d;
}

QString rankName(const QString &r)
{
    if (r == QStringLiteral("φ")) return QStringLiteral("ALL PERFECT");
    if (r == QStringLiteral("S")) return QStringLiteral("SUPERB");
    if (r == QStringLiteral("A")) return QStringLiteral("EXCELLENT");
    if (r == QStringLiteral("B")) return QStringLiteral("GOOD");
    if (r == QStringLiteral("C")) return QStringLiteral("PASS");
    return QStringLiteral("RETRY");
}

double kx(double logical, const QSize &sz)
{
    return logical * (sz.width() / 1280.0);
}
double ky(double logical, const QSize &sz)
{
    return logical * (sz.height() / 720.0);
}
}

ResultPage::ResultPage(QWidget *parent)
    : QWidget(parent)
{
    setObjectName(QStringLiteral("ResultPage"));
    setFocusPolicy(Qt::StrongFocus);
    setMinimumSize(960, 600);
    m_clock.start();

    m_retryBtn = new ElaPushButton(QStringLiteral("RETRY  //  再来一次  [ R ]"), this);
    m_retryBtn->setObjectName(QStringLiteral("btnRetry"));
    m_retryBtn->setIsAccent(false);
    m_retryBtn->setLightDefaultColor(kGold);
    m_retryBtn->setLightHoverColor(QColor(238, 255, 120));
    m_retryBtn->setLightPressColor(QColor(205, 232, 50));
    m_retryBtn->setLightTextColor(kInk);
    connect(m_retryBtn, &QPushButton::clicked, this, &ResultPage::retryRequested);

    m_backBtn = new ElaPushButton(QStringLiteral("BASE  //  返回主界面  [ ESC ]"), this);
    m_backBtn->setObjectName(QStringLiteral("btnBack"));
    m_backBtn->setLightDefaultColor(kInk);
    m_backBtn->setLightHoverColor(QColor(38, 46, 42));
    m_backBtn->setLightPressColor(QColor(0, 0, 0));
    m_backBtn->setLightTextColor(QColor(240, 244, 238));
    connect(m_backBtn, &QPushButton::clicked, this, &ResultPage::backRequested);

    m_anim.setInterval(33);
    connect(&m_anim, &QTimer::timeout, this, [this] { if (isVisible()) update(); });
    m_anim.start();
}

void ResultPage::setSong(const SongEntry &song, const ChartData &chart)
{
    m_chart = chart;
    m_songId = song.id;
}

void ResultPage::setResult(const PlayResult &r, const GameSettings &s, int boardRank, int boardCount,
                           bool newBest, const QString &syncNote)
{
    m_result = r;
    m_settings = s;
    m_boardRank = boardRank;
    m_boardCount = boardCount;
    m_newBest = newBest;
    m_syncNote = syncNote;
    m_clock.restart();
    update();
}

void ResultPage::captureAfterShown()
{
    update();
}

void ResultPage::resizeEvent(QResizeEvent *event)
{
    QWidget::resizeEvent(event);
    const int w = width(), h = height();
    m_retryBtn->setGeometry(static_cast<int>(kx(372, size())), static_cast<int>(ky(552, size())),
                            static_cast<int>(kx(320, size())), static_cast<int>(ky(60, size())));
    m_backBtn->setGeometry(static_cast<int>(kx(708, size())), static_cast<int>(ky(552, size())),
                           static_cast<int>(kx(280, size())), static_cast<int>(ky(60, size())));
    Q_UNUSED(w);
    Q_UNUSED(h);
}

void ResultPage::keyPressEvent(QKeyEvent *event)
{
    if (event->key() == Qt::Key_R) {
        emit retryRequested();
        event->accept();
        return;
    }
    if (event->key() == Qt::Key_Escape || event->key() == Qt::Key_Return || event->key() == Qt::Key_Enter) {
        emit backRequested();
        event->accept();
        return;
    }
    QWidget::keyPressEvent(event);
}

void ResultPage::paintEvent(QPaintEvent *event)
{
    Q_UNUSED(event);
    QPainter p(this);
    p.setRenderHint(QPainter::Antialiasing, true);
    p.setRenderHint(QPainter::TextAntialiasing, true);
    const double W = width(), H = height();
    const double sx = W / 1280.0, sy = H / 720.0;
    const double t = m_clock.nsecsElapsed() / 1e9;
    p.scale(sx, sy);

    // Paper bg + blueprint grid
    p.fillRect(QRectF(0, 0, 1280, 720), kPaper);
    p.setPen(QPen(QColor(10, 13, 12, 12), 1.0));
    for (int x = 0; x <= 1280; x += 48) p.drawLine(QPointF(x, 0), QPointF(x, 720));
    for (int y = 0; y <= 720; y += 48) p.drawLine(QPointF(0, y), QPointF(1280, y));

    // Top black bar
    p.setPen(Qt::NoPen);
    p.setBrush(kInk);
    p.drawRect(QRectF(0, 0, 1280, 38));
    p.setBrush(kGold);
    p.drawRect(QRectF(44, 13, 10, 10));
    txt(p, QStringLiteral("MISSION REPORT // TRACK COMPLETE"), 66, 24, 11, kGold,
        QStringLiteral("Consolas"), 700, Qt::AlignLeft | Qt::AlignBaseline, 0.5);
    txt(p, QStringLiteral("MV SYNCED · %1 BPM · %2 AT / %3 HD").arg(static_cast<int>(std::lround(m_chart.bpm)))
               .arg(m_chart.hardNotes.size()).arg(m_chart.standardNotes.size()),
        1236, 24, 10.5, QColor(240, 244, 238, 184), QStringLiteral("Consolas"), 400, Qt::AlignRight | Qt::AlignBaseline);
    p.setBrush(kGold);
    QPolygonF diag;
    diag << QPointF(1090, 38) << QPointF(1160, 38) << QPointF(1110, 96) << QPointF(1040, 96);
    p.drawPolygon(diag);

    const bool hard = m_settings.diff == QStringLiteral("hard");
    const QString diffName = hard ? QStringLiteral("HARD") : QStringLiteral("STANDARD");
    txt(p, m_chart.title, 54, 112, 38, kInk, QStringLiteral("Microsoft YaHei UI"), 900);
    txt(p, m_chart.subtitle + QStringLiteral("  ·  ") + diffName
               + (m_settings.autoPlay ? QStringLiteral("  ·  AUTOPLAY DEMO") : QStringLiteral("  ·  LIVE INPUT")),
        56, 140, 14, kDim, QStringLiteral("Bahnschrift"), 700);
    p.setPen(Qt::NoPen);
    p.setBrush(kInk);
    p.drawRect(QRectF(54, 154, 1280 - 108, 2));

    // Rank block
    const QRectF rb(54, 178, 286, 340);
    p.setBrush(kGold);
    p.setPen(QPen(kInk, 3.0));
    p.drawPath(chamfer(rb.x(), rb.y(), rb.width(), rb.height(), 24));
    p.save();
    p.setClipPath(chamfer(rb.x(), rb.y(), rb.width(), rb.height(), 24));
    p.setPen(QPen(QColor(10, 13, 11, 90), 2.0));
    for (int i = 0; i < 5; ++i) {
        const double x = rb.right() - 12 - i * 9;
        p.drawLine(QPointF(x, rb.top()), QPointF(x + 40, rb.top() - 40));
    }
    p.restore();
    txt(p, QStringLiteral("RANK // 评级"), rb.x() + 24, rb.y() + 36, 11, kInk, QStringLiteral("Consolas"), 700);
    const double pulse = 1.0 + 0.035 * std::sin(t * 2.2);
    p.save();
    p.translate(rb.center().x(), rb.center().y() - 4);
    p.scale(pulse, pulse);
    const QString rk = m_result.rank.isEmpty() ? QStringLiteral("—") : m_result.rank;
    txt(p, rk, 0, 0, rk == QStringLiteral("φ") ? 168 : 120, kInk,
        rk == QStringLiteral("φ") ? QStringLiteral("Times New Roman") : QStringLiteral("Bahnschrift"), 900, Qt::AlignCenter);
    p.restore();
    txt(p, QStringLiteral("GRADE // ") + rankName(rk), rb.center().x(), rb.y() + rb.height() - 28, 12, kInk,
        QStringLiteral("Consolas"), 700, Qt::AlignCenter, 0.6);

    // Data panel
    const QRectF dp(372, 178, 854, 340);
    p.setBrush(QColor(250, 251, 246, 214));
    p.setPen(QPen(kInk, 2.0));
    p.drawPath(chamfer(dp.x(), dp.y(), dp.width(), dp.height(), 20));
    txt(p, QStringLiteral("SCORE // 总分"), dp.x() + 30, dp.y() + 36, 10, kDim, QStringLiteral("Microsoft YaHei UI"), 700);
    txt(p, commaScore(m_result.score), dp.x() + 28, dp.y() + 94, 56, kInk, QStringLiteral("Bahnschrift"), 900, Qt::AlignLeft | Qt::AlignBaseline, 1.0);
    txt(p, QStringLiteral("ACCURACY // 准确率"), dp.right() - 30, dp.y() + 36, 10, kDim, QStringLiteral("Microsoft YaHei UI"), 700, Qt::AlignRight | Qt::AlignBaseline);
    txt(p, QStringLiteral("%1%").arg(m_result.accuracy, 0, 'f', 2), dp.right() - 30, dp.y() + 92, 44, kInk,
        QStringLiteral("Bahnschrift"), 900, Qt::AlignRight | Qt::AlignBaseline);
    p.setBrush(QColor(10, 13, 11, 56));
    p.setPen(Qt::NoPen);
    p.drawRect(QRectF(dp.x() + 30, dp.y() + 114, dp.width() - 60, 1));

    struct Stat { QString code; QString cjk; QString val; QColor col; };
    const Stat stats[4] = {
        {QStringLiteral("MAX CHAIN"), QStringLiteral("最大连击"), QStringLiteral("%1 / %2").arg(m_result.maxCombo).arg(m_result.total), kInk},
        {QStringLiteral("PERFECT"), QStringLiteral("完美"), QString::number(m_result.perfect), QColor(77, 122, 0)},
        {QStringLiteral("GOOD"), QStringLiteral("良好"), QString::number(m_result.good), QColor(13, 108, 133)},
        {QStringLiteral("MISS"), QStringLiteral("失误"), QString::number(m_result.miss), QColor(194, 71, 27)},
    };
    for (int i = 0; i < 4; ++i) {
        const double x = dp.x() + 34 + i * ((dp.width() - 64) / 4.0);
        txt(p, stats[i].code, x, dp.y() + 142, 10, kDim, QStringLiteral("Consolas"), 700);
        txt(p, stats[i].cjk, x + 86, dp.y() + 142, 9.5, kDim, QStringLiteral("Microsoft YaHei UI"), 600);
        txt(p, stats[i].val, x, dp.y() + 180, 29, stats[i].col, QStringLiteral("Bahnschrift"), 900);
    }

    // Distribution bar
    const double bx = dp.x() + 34, by = dp.y() + 204, bw = dp.width() - 68, bh = 16;
    const double tot = std::max(1, m_result.total);
    const double wP = m_result.perfect / tot * bw;
    const double wG = m_result.good / tot * bw;
    const double wM = m_result.miss / tot * bw;
    p.setBrush(QColor(10, 13, 11, 31));
    p.setPen(Qt::NoPen);
    p.drawRect(QRectF(bx, by, bw, bh));
    p.setBrush(kGold);
    p.drawRect(QRectF(bx, by, wP, bh));
    if (wP > 2) {
        p.setBrush(QColor(10, 13, 11, 217));
        for (double x = bx + 8; x < bx + wP - 2; x += 14) p.drawRect(QRectF(x, by, 1.5, bh));
    }
    p.setBrush(kCyan);
    p.drawRect(QRectF(bx + wP, by, wG, bh));
    p.setBrush(kOrange);
    p.drawRect(QRectF(bx + wP + wG, by, wM, bh));
    p.setBrush(Qt::NoBrush);
    p.setPen(QPen(kInk, 1.5));
    p.drawRect(QRectF(bx, by, bw, bh));
    txt(p, QStringLiteral("0"), bx, by + 32, 9, kDim, QStringLiteral("Consolas"), 500);
    txt(p, QStringLiteral("JUDGEMENT DISTRIBUTION // 判定分布"), bx + bw / 2, by + 32, 9, kDim,
        QStringLiteral("Consolas"), 500, Qt::AlignCenter);
    txt(p, QString::number(m_result.total), bx + bw, by + 32, 9, kDim, QStringLiteral("Consolas"), 500, Qt::AlignRight | Qt::AlignBaseline);

    p.setBrush(QColor(10, 13, 11, 56));
    p.setPen(Qt::NoPen);
    p.drawRect(QRectF(dp.x() + 30, dp.y() + 252, dp.width() - 60, 1));
    txt(p, QStringLiteral("EARLY  %1   ·   LATE  %2   ·   NOTES  %3   ·   BPM %4   ·   GRID 16TH")
               .arg(m_result.early).arg(m_result.late).arg(m_result.total)
               .arg(static_cast<int>(std::lround(m_chart.bpm))),
        dp.x() + 34, dp.y() + 282, 11.5, QColor(28, 37, 33), QStringLiteral("Consolas"), 700);
    const bool mvOk = m_settings.mv && m_result.videoOk;
    txt(p, QStringLiteral("MV SYNC: ") + (mvOk ? QStringLiteral("LOCKED") : QStringLiteral("FALLBACK"))
               + QStringLiteral("   ·   ") + (m_settings.autoPlay ? QStringLiteral("AUTOPLAY DEMO") : QStringLiteral("LIVE INPUT")),
        dp.x() + 34, dp.y() + 304, 10, kDim, QStringLiteral("Consolas"), 500);
    txt(p, QStringLiteral("ENDFIELD // 01"), dp.right() - 30, dp.y() + 304, 10, kDim,
        QStringLiteral("Consolas"), 700, Qt::AlignRight | Qt::AlignBaseline);

    // 排行榜名次 + 同步星集控状态（第 5 行，仍落在数据面板内）
    {
        QString boardText;
        if (m_settings.autoPlay) {
            boardText = QStringLiteral("LEADERBOARD // 演示模式不入榜");
        } else if (m_boardRank > 0) {
            boardText = QStringLiteral("LEADERBOARD // 第 %1 名 / 共 %2 条").arg(m_boardRank).arg(m_boardCount);
            if (m_newBest) boardText += QStringLiteral("  ·  NEW BEST");
        } else {
            boardText = QStringLiteral("LEADERBOARD // 未上榜");
        }
        const QString syncText = m_syncNote.isEmpty() ? QStringLiteral("SYNC // 未启用") : m_syncNote;
        txt(p, boardText, dp.x() + 34, dp.y() + 325, 11, kInk, QStringLiteral("Microsoft YaHei UI"), 700);
        txt(p, syncText, dp.right() - 30, dp.y() + 325, 10.5, kDim, QStringLiteral("Microsoft YaHei UI"), 600,
            Qt::AlignRight | Qt::AlignBaseline);
    }

    // Brand chip
    p.setPen(Qt::NoPen);
    p.setBrush(kInk);
    p.drawPath(chamfer(1048, 552, 178, 60, 12));
    p.setBrush(kGold);
    p.drawRect(QRectF(1048, 566, 4, 32));
    txt(p, QStringLiteral("ENDFIELD"), 1137, 590, 21, kGold, QStringLiteral("Bahnschrift"), 900, Qt::AlignCenter, 1.5);
    txt(p, QStringLiteral("RHYTHM PROTOCOL // %1 BPM").arg(static_cast<int>(std::lround(m_chart.bpm))), 54, 720 - 24, 10, kDim,
        QStringLiteral("Consolas"), 500);

    // Hint above the Ela buttons
    txt(p, QStringLiteral("// 点击按钮或按 R 重试 · ESC 返回主界面"), 372, 552 + 88 - 10, 11, kDim,
        QStringLiteral("Microsoft YaHei UI"), 600);
}