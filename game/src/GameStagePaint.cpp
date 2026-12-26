#include "GameStage.h"

#include <QFontMetricsF>
#include <QLinearGradient>
#include <QPainter>
#include <QPainterPath>
#include <QRadialGradient>
#include <algorithm>
#include <cmath>

namespace {
const QColor kInk(5, 8, 8);
const QColor kGold(228, 255, 63);
const QColor kOrange(255, 138, 61);
const QColor kCyan(111, 230, 255);
const QColor kWhite(240, 244, 238);
const QColor kGray(170, 184, 176);
constexpr double kBaseSpeed = 318.0;
constexpr double kLaneSpan = 86.0;

QColor laneCol(int lane)
{
    static const QColor cols[4] = {QColor(228, 255, 63), QColor(243, 245, 239),
                                   QColor(111, 230, 255), QColor(255, 138, 61)};
    return cols[lane % 4];
}

QColor fade(QColor c, double a)
{
    c.setAlphaF(std::clamp(a, 0.0, 1.0));
    return c;
}

double easeOut(double t) { t = std::clamp(t, 0.0, 1.0); return 1.0 - (1.0 - t) * (1.0 - t); }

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

QFont fontOf(const QString &family, double px, int weight, double spacing = 0.0)
{
    QFont f(family);
    f.setPixelSize(std::max(6, static_cast<int>(std::lround(px))));
    f.setWeight(static_cast<QFont::Weight>(weight));
    if (spacing != 0.0) f.setLetterSpacing(QFont::AbsoluteSpacing, spacing);
    return f;
}

void txt(QPainter &p, const QString &s, double x, double y, double px, const QColor &c,
         const QString &fam = QStringLiteral("Bahnschrift"), int weight = 700,
         int align = Qt::AlignLeft | Qt::AlignBaseline, double spacing = 0.0)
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

void glow(QPainter &p, double x, double y, double radius, const QColor &col, double alpha)
{
    QRadialGradient g(x, y, 0, x, y, radius);
    g.setColorAt(0.0, fade(col, 0.70 * alpha));
    g.setColorAt(0.4, fade(col, 0.25 * alpha));
    g.setColorAt(1.0, fade(col, 0.0));
    p.save();
    p.setCompositionMode(QPainter::CompositionMode_Plus);
    p.setPen(Qt::NoPen);
    p.setBrush(g);
    p.drawEllipse(QPointF(x, y), radius, radius);
    p.restore();
}

QString fmtScore(double s)
{
    const long long v = static_cast<long long>(std::floor(s + 0.5));
    return QStringLiteral("%1").arg(v).rightJustified(7, QLatin1Char('0'), false).replace(QLatin1Char(','), QLatin1Char(','));
}

QString fmtScoreComma(double s)
{
    const long long v = static_cast<long long>(std::floor(s + 0.5));
    QString digits = QString::number(v);
    for (int i = digits.size() - 3; i > 0; i -= 3) digits.insert(i, QLatin1Char(','));
    return digits;
}

QString fmtTime(double t)
{
    const int sec = std::max(0, static_cast<int>(t));
    return QStringLiteral("%1:%2").arg(sec / 60).arg(sec % 60, 2, 10, QLatin1Char('0'));
}
}

void GameStage::paintEvent(QPaintEvent *event)
{
    Q_UNUSED(event);
    QPainter p(this);
    p.setRenderHint(QPainter::Antialiasing, true);
    p.setRenderHint(QPainter::TextAntialiasing, true);
    p.fillRect(rect(), QColor(2, 5, 10));
    if (m_viewScale <= 0.0) return;
    const double jt = (m_mode == Mode::Countdown) ? 0.0 : (m_mode == Mode::Idle ? 0.0 : judgeTime());
    const double raw = rawTime();
    p.save();
    p.setClipRect(m_viewRect);
    p.translate(m_viewOx, m_viewOy);
    p.scale(m_viewScale, m_viewScale);
    paintStage(p, jt, raw);
    p.restore();
}

void GameStage::paintStage(QPainter &p, double jt, double raw)
{
    const double t = std::max(0.0, jt);
    const double energy = m_chart.sectionEnergy(t);
    const QString glowName = m_chart.sectionName(t);
    if (m_mode == Mode::Idle) {
        drawBackground(p, t, energy, glowName);
        return;
    }
    double poseX = 640.0, poseY = 520.0, rot = 0.0, spd = 1.0;
    m_chart.poseAt(t, poseX, poseY, rot, spd);
    if (m_shake > 0.05) {
        const double ph = m_wall.nsecsElapsed() / 1e6;
        p.translate(std::sin(ph * 0.09) * m_shake, std::cos(ph * 0.11) * m_shake);
    }
    drawBackground(p, t, energy, glowName);
    if (m_mode == Mode::Playing || m_mode == Mode::Paused) {
        drawPlayfield(p, jt);
        drawHud(p, jt);
    }
    if (m_mode == Mode::Countdown) drawCountdown(p, raw);
    if (m_mode == Mode::Paused) drawPausedDim(p);
}

void GameStage::drawFallback(QPainter &p, double t, double energy, const QString &glowName)
{
    // 无 MV 时的静态底图：只有固定渐变 + 标题 + 静态网格（不做任何动态背景特效）
    Q_UNUSED(t);
    Q_UNUSED(energy);
    Q_UNUSED(glowName);
    p.fillRect(QRectF(0, 0, 1280, 720), QColor(10, 14, 13));
    QRadialGradient g(1280 * 0.52, 360, 40, 1280 * 0.52, 360, 720);
    g.setColorAt(0.0, QColor(36, 56, 51, 217));
    g.setColorAt(0.55, QColor(14, 22, 20, 230));
    g.setColorAt(1.0, QColor(6, 9, 8));
    p.fillRect(QRectF(0, 0, 1280, 720), g);

    p.save();
    p.setOpacity(0.08);
    txt(p, m_chart.title, 1240, 300, 120, kGold, QStringLiteral("Microsoft YaHei UI"), 900, Qt::AlignRight | Qt::AlignBaseline);
    txt(p, (m_chart.subtitle.isEmpty() ? m_chart.title : m_chart.subtitle).toUpper(), 1240, 350, 30, kWhite,
        QStringLiteral("Bahnschrift"), 800, Qt::AlignRight | Qt::AlignBaseline);
    p.restore();

    p.setPen(QPen(QColor(210, 232, 220, 15), 1.0));
    for (int x = 0; x <= 1280; x += 64) p.drawLine(QPointF(x, 0), QPointF(x, 720));
    for (int y = 0; y <= 720; y += 64) p.drawLine(QPointF(0, y), QPointF(1280, y));
}

void GameStage::drawBackground(QPainter &p, double t, double energy, const QString &glowName)
{
    // 背景只做静态底图 + 固定压暗/网格/暗角；不加脉冲光晕、扫描线、侧边灯条或全屏闪白
    Q_UNUSED(t);
    Q_UNUSED(energy);
    Q_UNUSED(glowName);
    bool shown = false;
    if (m_set.mv && m_videoOk && !m_bg.isNull()) {
        p.drawImage(QRectF(0, 0, 1280, 720), m_bg, QRectF(0, 0, m_bg.width(), m_bg.height()));
        shown = true;
    } else {
        drawFallback(p, 0.0, 0.0, QString());
    }

    const double veil = shown ? 0.58 : 0.30;
    QLinearGradient vg(0, 0, 0, 720);
    vg.setColorAt(0.0, QColor(5, 8, 8, 220));
    vg.setColorAt(0.22, QColor(5, 8, 8, static_cast<int>((veil - 0.06) * 255)));
    vg.setColorAt(0.62, QColor(5, 8, 8, static_cast<int>((veil - 0.02) * 255)));
    vg.setColorAt(1.0, QColor(4, 7, 7, 230));
    p.fillRect(QRectF(0, 0, 1280, 720), vg);

    p.save();
    p.setPen(QPen(QColor(232, 242, 235, 9), 1.0));
    for (int x = 0; x <= 1280; x += 80) p.drawLine(QPointF(x, 0), QPointF(x, 720));
    for (int y = 0; y <= 720; y += 80) p.drawLine(QPointF(0, y), QPointF(1280, y));
    p.restore();

    QRadialGradient vig(640, 360, 720 * 0.30, 640, 360, 720 * 0.9);
    vig.setColorAt(0.0, QColor(0, 0, 0, 0));
    vig.setColorAt(1.0, QColor(0, 0, 0, 140));
    p.fillRect(QRectF(0, 0, 1280, 720), vig);
}

void GameStage::drawTapShape(QPainter &p, double x, double y, double rot, const QColor &col, double scale, double alpha)
{
    // 扁平胶囊：宽 62 × 高 22，外圈描边 + 内芯亮条
    p.save();
    p.setOpacity(std::clamp(alpha, 0.0, 1.0));
    p.translate(x, y);
    p.rotate(rot * 180.0 / M_PI);
    p.scale(scale, scale);
    p.setPen(Qt::NoPen);
    p.setBrush(fade(col, 0.16));
    p.drawRoundedRect(QRectF(-35, -14, 70, 28), 14, 14);
    p.setBrush(QColor(8, 11, 11, 232));
    p.setPen(QPen(col, 2.8));
    p.drawRoundedRect(QRectF(-31, -11, 62, 22), 11, 11);
    p.setPen(Qt::NoPen);
    p.setBrush(col);
    p.drawRoundedRect(QRectF(-23, -4.5, 46, 9), 4.5, 4.5);
    p.setBrush(QColor(255, 255, 255, 220));
    p.drawRoundedRect(QRectF(-15, -1.6, 30, 3.2), 1.6, 1.6);
    p.restore();
}

void GameStage::drawFlickShape(QPainter &p, double x, double y, double rot, double scale, double alpha)
{
    p.save();
    p.setOpacity(std::clamp(alpha, 0.0, 1.0));
    p.translate(x, y);
    p.rotate(rot * 180.0 / M_PI);
    p.scale(scale, scale);
    p.setPen(Qt::NoPen);
    p.setBrush(fade(kOrange, 0.20));
    p.drawRoundedRect(QRectF(-36, -15, 72, 30), 15, 15);
    p.setBrush(QColor(10, 11, 9, 240));
    p.setPen(QPen(kOrange, 2.8));
    p.drawRoundedRect(QRectF(-32, -12, 64, 24), 12, 12);
    p.setPen(QPen(kGold, 3.2, Qt::SolidLine, Qt::RoundCap, Qt::RoundJoin));
    p.setBrush(Qt::NoBrush);
    QPainterPath chev;
    chev.moveTo(-9, 3);
    chev.lineTo(0, -6);
    chev.lineTo(9, 3);
    p.drawPath(chev);
    p.setPen(Qt::NoPen);
    p.setBrush(kGold);
    p.drawRoundedRect(QRectF(-2.0, -1, 4.0, 7), 2, 2);
    p.setBrush(kOrange);
    p.drawRoundedRect(QRectF(-27, -2, 8, 4), 2, 2);
    p.drawRoundedRect(QRectF(19, -2, 8, 4), 2, 2);
    p.restore();
}

void GameStage::drawDragShape(QPainter &p, double x, double y, double rot, double scale, double alpha)
{
    p.save();
    p.setOpacity(std::clamp(alpha, 0.0, 1.0));
    p.translate(x, y);
    p.rotate(rot * 180.0 / M_PI);
    p.scale(scale, scale);
    p.setPen(QPen(kGold, 2.2));
    p.setBrush(QColor(9, 11, 10, 235));
    p.drawRoundedRect(QRectF(-19, -6, 38, 12), 6, 6);
    p.setPen(Qt::NoPen);
    p.setBrush(kGold);
    p.drawRoundedRect(QRectF(-10, -1.8, 20, 3.6), 1.8, 1.8);
    p.setOpacity(std::clamp(alpha, 0.0, 1.0) * 0.45);
    p.setPen(QPen(kGold, 1.2));
    p.setBrush(Qt::NoBrush);
    p.drawRoundedRect(QRectF(-25, -10, 50, 20), 10, 10);
    p.restore();
}

void GameStage::drawHitFx(QPainter &p, double x, double y, double size, double alpha, const QColor &col, double lw)
{
    const double L = size * 0.34;
    p.save();
    p.setOpacity(std::clamp(alpha, 0.0, 1.0));
    p.setPen(QPen(col, std::max(0.5, lw), Qt::SolidLine, Qt::FlatCap));
    for (int sx : {-1, 1}) {
        for (int sy : {-1, 1}) {
            const QPointF a(x + sx * size, y + sy * size - sy * L);
            const QPointF corner(x + sx * size, y + sy * size);
            const QPointF b(x + sx * size - sx * L, y + sy * size);
            p.drawLine(a, corner);
            p.drawLine(corner, b);
        }
    }
    p.restore();
}

void GameStage::drawNote(QPainter &p, const NoteState &n, double jt, double poseX, double poseY, double rot,
                         double lineSpeed, double look)
{
    const double dt = n.base.t - jt;
    // 按住中的长条（state==1）不受“头音过线 0.3s 裁切”影响：头钉在判定线、尾端继续收缩到线
    const bool holding = (n.base.type == QStringLiteral("hold") && n.state == 1);
    if (dt > look) return;
    if (!holding && dt < -0.30) return;
    const double rad = rot * M_PI / 180.0;
    const double tx = std::cos(rad), ty = std::sin(rad);
    const double ux = std::sin(rad), uy = -std::cos(rad);
    const double eff = kBaseSpeed * lineSpeed * m_set.speed;
    // poseX/poseY 已是该轨（单个键位）自己的判定线落点
    const double bx = poseX;
    const double by = poseY;
    const double travel = dt * eff;
    const double x = bx + ux * travel;
    const double y = by + uy * travel;
    const double fadeA = dt > look - 0.2 ? std::clamp((look - dt) / 0.2, 0.0, 1.0) : 1.0;
    const bool near = std::abs(dt) < 0.065 + 0.03;
    const QColor col = laneCol(n.base.lane);
    const double nowMs = m_wall.nsecsElapsed() / 1e6;

    if (n.base.type == QStringLiteral("hold")) {
        const double tailTravel = ((n.base.t + n.base.dur) - jt) * eff;
        if (holding && tailTravel <= 4.0) return;
        const double hx = holding ? bx : x;
        const double hy = holding ? by : y;
        const double tailX = bx + ux * tailTravel;
        const double tailY = by + uy * tailTravel;
        const double dx = tailX - hx, dy = tailY - hy;
        const double len = std::hypot(dx, dy);
        const double pulse = holding ? (0.5 + 0.5 * std::sin(nowMs / 38.0)) : 0.0;
        p.save();
        p.setBrush(Qt::NoBrush);
        // 按住期间：整条外发光
        if (holding) {
            p.setPen(QPen(fade(col, 0.20 + 0.14 * pulse), 56.0, Qt::SolidLine, Qt::RoundCap));
            p.drawLine(QPointF(hx, hy), QPointF(tailX, tailY));
        }
        p.setPen(QPen(QColor(5, 8, 8, 224), 28.0, Qt::SolidLine, Qt::FlatCap));
        p.drawLine(QPointF(hx, hy), QPointF(tailX, tailY));
        p.setPen(QPen(fade(col, holding ? 0.42 : 0.28), 22.0, Qt::SolidLine, Qt::FlatCap));
        p.drawLine(QPointF(hx, hy), QPointF(tailX, tailY));
        p.setPen(QPen(fade(col, 0.92), holding ? 11.0 : 10.0, Qt::SolidLine, Qt::FlatCap));
        p.drawLine(QPointF(hx, hy), QPointF(tailX, tailY));
        p.setPen(QPen(QColor(255, 255, 255, 224), holding ? 3.4 : 2.4, Qt::SolidLine, Qt::FlatCap));
        p.drawLine(QPointF(hx, hy), QPointF(tailX, tailY));
        if (len > 20.0) {
            const double ex = dx / len, ey = dy / len;
            // 流速纹：沿长条从尾端向判定线流动的亮段
            const double spacing = 46.0;
            const double flow = std::fmod(nowMs * 0.085, spacing);
            const double seg = holding ? 22.0 : 14.0;
            p.setPen(QPen(fade(kWhite, holding ? 0.92 : 0.62), holding ? 5.0 : 3.4, Qt::SolidLine, Qt::RoundCap));
            for (double s = flow; s < len - 8.0; s += spacing) {
                const double ax = tailX - ex * s;
                const double ay = tailY - ey * s;
                p.drawLine(QPointF(ax, ay), QPointF(ax - ex * seg, ay - ey * seg));
            }
            p.setPen(QPen(QColor(10, 13, 12, 176), 2.0));
            for (double d = 18.0; d < len; d += 34.0) {
                const double k = d / len;
                const double px = hx + dx * k;
                const double py = hy + dy * k;
                p.drawLine(QPointF(px - tx * 12, py - ty * 12), QPointF(px + tx * 12, py + ty * 12));
            }
        }
        // 尾端封口（按住时随脉冲轻微鼓动）
        p.save();
        p.translate(tailX, tailY);
        p.rotate(rot);
        const double capScale = holding ? 1.0 + 0.08 * pulse : 1.0;
        p.scale(capScale, capScale);
        p.setBrush(holding ? fade(col, 0.96) : col);
        p.setPen(QPen(kInk, 3.0));
        p.drawRoundedRect(QRectF(-25, -7.5, 50, 15), 7.5, 7.5);
        p.setPen(Qt::NoPen);
        p.setBrush(kInk);
        p.drawRoundedRect(QRectF(-13, -1.6, 26, 3.2), 1.6, 1.6);
        p.restore();
        p.restore();
        if (n.state == 0) {
            glow(p, x, y, 76.0, col, fadeA);
            drawTapShape(p, x, y, rad, col, near ? 1.07 : 1.0, fadeA);
        } else if (n.state == 1) {
            // 按住：命中点脉冲光 + 双环扩散 + 钉在判定线的头音
            glow(p, bx, by, 96.0 + 12.0 * pulse, col, 0.95);
            p.save();
            p.setBrush(Qt::NoBrush);
            const double rr = 30.0 + 10.0 * pulse;
            p.setPen(QPen(fade(kWhite, 0.82), 3.5));
            p.drawEllipse(QPointF(bx, by), rr, rr);
            p.setPen(QPen(fade(col, 0.55 + 0.35 * pulse), 2.2));
            p.drawEllipse(QPointF(bx, by), rr + 9.0, rr + 9.0);
            p.restore();
            drawTapShape(p, bx, by, rad, col, 1.02 + 0.07 * pulse, 1.0);
        }
        return;
    }
    if (n.base.type == QStringLiteral("tap")) {
        glow(p, x, y, 68.0 * (near ? 1.08 : 0.95), col, fadeA);
        drawTapShape(p, x, y, rad, col, near ? 1.09 : 1.0, fadeA);
    } else if (n.base.type == QStringLiteral("flick")) {
        glow(p, x, y, 78.0 * (near ? 1.08 : 1.0), kOrange, fadeA);
        drawFlickShape(p, x, y, rad, near ? 1.08 : 1.0, fadeA);
    } else {
        glow(p, x, y, 50.0 * (near ? 1.1 : 0.95), col, fadeA);
        drawDragShape(p, x, y, rad, near ? 1.12 : 1.0, fadeA);
        if (n.embedded) {
            // 长条内嵌 DRAG：外圈加一道白环，提示「按住中也要再点一下」
            p.save();
            p.setOpacity(std::clamp(fadeA, 0.0, 1.0));
            p.translate(x, y);
            p.rotate(rot * 180.0 / M_PI);
            p.setBrush(Qt::NoBrush);
            p.setPen(QPen(fade(kWhite, 0.88), near ? 2.6 : 2.0));
            p.drawRoundedRect(QRectF(-27, -13, 54, 26), 13, 13);
            p.restore();
        }
    }
}

void GameStage::drawPlayfield(QPainter &p, double jt)
{
    // 每个键位（轨道）各自算自己的判定线位姿：单轨可独立平移 / 旋转 / 变速
    p.save();
    static const QString keyNames[4] = {QStringLiteral("D"), QStringLiteral("F"), QStringLiteral("J"), QStringLiteral("K")};
    for (int i = 0; i < 4; ++i) {
        double bx = 640.0, by = 520.0, rot = 0.0, lineSpeed = 1.0;
        lanePoseAt(std::max(-0.5, jt), i, bx, by, rot, lineSpeed);
        const double rad = rot * M_PI / 180.0;
        const double tx = std::cos(rad), ty = std::sin(rad);
        const double ux = std::sin(rad), uy = -std::cos(rad);
        const QColor col = laneCol(i);
        QLinearGradient lg(bx, by, bx + ux * 680, by + uy * 680);
        lg.setColorAt(0.0, fade(col, 0.42));
        lg.setColorAt(0.45, fade(col, 0.10));
        lg.setColorAt(1.0, fade(col, 0.0));
        p.setPen(QPen(QBrush(lg), 1.6));
        p.drawLine(QPointF(bx, by), QPointF(bx + ux * 690, by + uy * 690));
        p.setPen(Qt::NoPen);
        // 铺面引导：沿轨道每拍一枚刻度（距离按当前速度伸缩），告诉玩家音符还有几拍落到判定条
        {
            const double eff = kBaseSpeed * lineSpeed * m_set.speed;
            const double beatLen = m_chart.beat * eff;
            if (beatLen > 8.0) {
                const double ph = jt > 0.0 ? std::fmod(jt, m_chart.beat) : 0.0;
                const double d0 = (m_chart.beat - ph) * eff;
                for (int k = 0; k < 14; ++k) {
                    const double d = d0 + k * beatLen;
                    if (d > 720.0) break;
                    const double fadeA = std::clamp(1.0 - d / 720.0, 0.0, 1.0);
                    const double px = bx + ux * d, py = by + uy * d;
                    const double tickW = (k % 4 == 0) ? 13.0 : 7.0;   // 每 4 拍（小节强拍）刻度更长
                    p.setPen(QPen(fade(col, (k % 4 == 0 ? 0.42 : 0.24) * fadeA), k % 4 == 0 ? 2.2 : 1.4, Qt::SolidLine, Qt::RoundCap));
                    p.drawLine(QPointF(px - tx * tickW, py - ty * tickW), QPointF(px + tx * tickW, py + ty * tickW));
                }
            }
        }

        // 轨道命中光柱：沿轨道向后拖出渐隐光带 + 判定线上横向闪光
        const double beam = m_laneBeam[i];
        if (beam > 0.02) {
            QLinearGradient bg(bx, by, bx + ux * 560, by + uy * 560);
            bg.setColorAt(0.0, fade(col, 0.72 * beam));
            bg.setColorAt(0.35, fade(col, 0.30 * beam));
            bg.setColorAt(1.0, fade(col, 0.0));
            p.setPen(QPen(QBrush(bg), 70.0, Qt::SolidLine, Qt::FlatCap));
            p.drawLine(QPointF(bx, by), QPointF(bx + ux * 560, by + uy * 560));
            const double bw2 = 42.0 + 14.0 * beam;
            p.setPen(QPen(fade(col, 0.90 * beam), 12.0 + 8.0 * beam, Qt::SolidLine, Qt::RoundCap));
            p.drawLine(QPointF(bx - tx * bw2, by - ty * bw2), QPointF(bx + tx * bw2, by + ty * bw2));
            p.setPen(QPen(fade(kWhite, 0.85 * beam), 4.0, Qt::SolidLine, Qt::RoundCap));
            p.drawLine(QPointF(bx - tx * bw2 * 0.6, by - ty * bw2 * 0.6), QPointF(bx + tx * bw2 * 0.6, by + ty * bw2 * 0.6));
        }

        // 轨道点击动画：按下时沿轨道向下的光带 + 判定点横向扩散波纹
        const double tap = m_laneTap[i];
        if (tap > 0.02) {
            const double ease = tap * tap;
            QLinearGradient dg(bx, by, bx - ux * 240, by - uy * 240);
            dg.setColorAt(0.0, fade(col, 0.45 * ease));
            dg.setColorAt(1.0, fade(col, 0.0));
            p.setPen(QPen(QBrush(dg), 54.0, Qt::SolidLine, Qt::FlatCap));
            p.drawLine(QPointF(bx, by), QPointF(bx - ux * 240, by - uy * 240));
            p.save();
            p.translate(bx, by);
            p.rotate(rot);
            const double grow = 1.0 - tap;
            const double hw = 44.0 + 52.0 * grow;
            const double hh = 7.0 + 20.0 * tap;
            p.setBrush(Qt::NoBrush);
            p.setPen(QPen(fade(col, 0.85 * tap), 3.0, Qt::SolidLine, Qt::RoundCap));
            p.drawRoundedRect(QRectF(-hw, -hh, hw * 2.0, hh * 2.0), hh, hh);
            p.setPen(QPen(fade(kWhite, 0.70 * ease), 1.6));
            p.drawRoundedRect(QRectF(-hw * 0.62, -hh * 0.55, hw * 1.24, hh * 1.1), hh, hh);
            p.restore();
        }

        // 单键位判定线：扁平条，按点击强度下压 + 节拍脉动
        p.save();
        p.translate(bx, by);
        p.rotate(rot);
        const double beatPos = jt > 0.0 ? std::fmod(jt / m_chart.beat, 1.0) : 0.0;
        const double pulse = std::exp(-beatPos * 5.0);
        const double half = (kLaneSpan * 0.5 - 3.0) * (1.0 + 0.10 * tap);
        const double drop = 2.0 * tap;
        p.setPen(Qt::NoPen);
        p.setBrush(QColor(5, 8, 8, 230));
        p.drawRoundedRect(QRectF(-half - 5, -10 + drop, half * 2 + 10, 20), 8, 8);
        p.setBrush(fade(col, 0.30 + 0.18 * pulse + 0.35 * tap));
        p.drawRoundedRect(QRectF(-half, -6 + drop, half * 2, 12), 6, 6);
        QLinearGradient core(-half, 0, half, 0);
        core.setColorAt(0.0, fade(QColor(255, 255, 255), 0.0));
        core.setColorAt(0.12, QColor(255, 255, 255));
        core.setColorAt(0.5, col);
        core.setColorAt(0.88, QColor(255, 255, 255));
        core.setColorAt(1.0, fade(QColor(255, 255, 255), 0.0));
        p.setBrush(core);
        p.drawRoundedRect(QRectF(-half + 4, -2.5 + drop, half * 2 - 8, 5), 2.5, 2.5);
        p.setBrush(fade(col, 0.9));
        p.drawRoundedRect(QRectF(-2.0, -8 + drop, 4.0, 16), 2, 2);
        p.restore();

        // 键位垫：跟着该轨判定线走（在判定线下方 92px，与 v1.2.1 同位），按下时下压 + 缩放 + 发光
        const double w = 62.0, h = 30.0;
        const bool pressed = m_keyDown[i] || m_lanePress[i] > 0.05
                             || (m_set.autoPlay && jt >= 0.0 && m_autoHeld[i] > jt);
        const double press = std::max(m_lanePress[i], m_laneTap[i]);
        const double padX = bx - ux * (92.0 - 6.0 * press);
        const double padY = by - uy * (92.0 - 6.0 * press);
        if (pressed || press > 0.05) glow(p, padX, padY, 74.0, col, 0.9);
        p.save();
        p.translate(padX, padY);
        p.rotate(rot);
        const double sc = pressed ? 0.93 : 1.0;
        p.scale(sc, sc);
        p.setBrush(pressed ? col : QColor(8, 11, 11, 219));
        p.setPen(QPen(pressed ? kInk : fade(col, 0.86), pressed ? 2.6 : 1.6));
        p.drawRoundedRect(QRectF(-w / 2, -h / 2, w, h), 9, 9);
        p.setPen(Qt::NoPen);
        if (!pressed) {
            p.setBrush(fade(col, 0.9));
            p.drawRect(QRectF(-w / 2 + 7, -h / 2 + 6, 3, 9));
            txt(p, QStringLiteral("0") + QString::number(i + 1), -w / 2 + 13, -h / 2 + 15, 8, fade(col, 0.8),
                QStringLiteral("Consolas"), 700);
        }
        txt(p, keyNames[i], 0, 0, 19, pressed ? kInk : fade(col, 0.98),
            QStringLiteral("Bahnschrift"), 800, Qt::AlignCenter);
        p.restore();
    }

    // 音符：每条轨道按自己的判定线位姿 / 速度推进
    for (const NoteState &n : m_notes) {
        if (n.state == 2 || n.state == 3 || n.state == 4) continue;
        double px = 640.0, py = 520.0, nrot = 0.0, lineSpeed = 1.0;
        lanePoseAt(std::max(-0.5, jt), n.base.lane, px, py, nrot, lineSpeed);
        const double eff = kBaseSpeed * lineSpeed * m_set.speed;
        const double look = 950.0 / std::max(120.0, eff);
        drawNote(p, n, jt, px, py, nrot, lineSpeed, look);
    }

    // Drag chain connectors
    p.save();
    QPen dashPen(fade(kGold, 0.6), 2.5, Qt::CustomDashLine);
    dashPen.setDashPattern({6.0, 7.0});
    p.setPen(dashPen);
    for (int lane = 0; lane < 4; ++lane) {
        double lpx = 640.0, lpy = 520.0, lrot = 0.0, lspd = 1.0;
        lanePoseAt(std::max(-0.5, jt), lane, lpx, lpy, lrot, lspd);
        const double eff = kBaseSpeed * lspd * m_set.speed;
        const double look = 950.0 / std::max(120.0, eff);
        const NoteState *prev = nullptr;
        for (const NoteState &n : m_notes) {
            if (n.base.type != QStringLiteral("drag") || n.base.lane != lane) continue;
            if (n.state == 2 || n.state == 3 || n.state == 4) { prev = nullptr; continue; }
            const double dt = n.base.t - jt;
            if (dt > look || dt < -0.25) { prev = nullptr; continue; }
            if (prev && n.base.t - prev->base.t <= 0.55) {
                double ax = 0.0, ay = 0.0, bx2 = 0.0, by2 = 0.0;
                laneNotePos(prev->base, jt, ax, ay);
                laneNotePos(n.base, jt, bx2, by2);
                p.drawLine(QPointF(ax, ay), QPointF(bx2, by2));
            }
            prev = &n;
        }
    }
    p.restore();

    // Hit FX
    for (const FxBurst &b : m_bursts) {
        const double u = std::clamp(b.t / b.dur, 0.0, 1.0);
        const double r = b.r0 + (b.r1 - b.r0) * easeOut(u);
        const double a = std::pow(1.0 - u, 1.6);
        QRadialGradient rg(b.x, b.y, r);
        rg.setColorAt(0.0, fade(kWhite, 0.90 * a));
        rg.setColorAt(0.35, fade(b.col, 0.78 * a));
        rg.setColorAt(1.0, fade(b.col, 0.0));
        p.save();
        p.setCompositionMode(QPainter::CompositionMode_Plus);
        p.setPen(Qt::NoPen);
        p.setBrush(rg);
        p.drawEllipse(QPointF(b.x, b.y), r, r);
        p.restore();
    }
    for (const FxRing &rg : m_rings) {
        const double u = std::clamp(rg.t / rg.dur, 0.0, 1.0);
        const double r = rg.r0 + (rg.r1 - rg.r0) * easeOut(u);
        const double a = std::pow(1.0 - u, 1.4);
        p.save();
        p.setBrush(Qt::NoBrush);
        p.setPen(QPen(fade(rg.col, a * 0.55), std::max(2.0, rg.lw * 2.2 * (1.0 - 0.6 * u)), Qt::SolidLine, Qt::RoundCap));
        p.drawEllipse(QPointF(rg.x, rg.y), r, r);
        p.setPen(QPen(fade(rg.col, a), std::max(1.2, rg.lw * (1.0 - 0.65 * u)), Qt::SolidLine, Qt::RoundCap));
        p.drawEllipse(QPointF(rg.x, rg.y), r, r);
        p.setPen(QPen(fade(kWhite, a * 0.75), 1.6));
        p.drawEllipse(QPointF(rg.x, rg.y), r * 0.62, r * 0.62);
        p.restore();
    }
    for (const FxStreak &s : m_streaks) {
        const double u = std::clamp(s.t / s.dur, 0.0, 1.0);
        const double a = std::pow(1.0 - u, 1.5);
        const double curLen = s.len * (0.45 + 0.55 * easeOut(u));
        const double dx = std::cos(s.ang), dy = std::sin(s.ang);
        p.save();
        p.setPen(QPen(fade(s.col, a), std::max(1.5, s.width * (1.0 - 0.5 * u)), Qt::SolidLine, Qt::RoundCap));
        p.drawLine(QPointF(s.x - dx * curLen * 0.5, s.y - dy * curLen * 0.5),
                   QPointF(s.x + dx * curLen * 0.5, s.y + dy * curLen * 0.5));
        p.setPen(QPen(fade(kWhite, a), std::max(1.5, s.width * 0.38), Qt::SolidLine, Qt::RoundCap));
        p.drawLine(QPointF(s.x - dx * curLen * 0.30, s.y - dy * curLen * 0.30),
                   QPointF(s.x + dx * curLen * 0.30, s.y + dy * curLen * 0.30));
        p.restore();
    }
    for (const FxBracket &b : m_brackets) {
        const double u = std::clamp(b.t / b.dur, 0.0, 1.0);
        const double sz = b.size0 + (b.size1 - b.size0) * easeOut(u);
        drawHitFx(p, b.x, b.y, sz, (1.0 - u) * 0.95, b.col, b.lw * (1.0 - u * 0.5));
    }
    for (const FxParticle &q : m_particles) {
        const double a = std::clamp(q.life / std::max(1e-4, q.max), 0.0, 1.0);
        p.save();
        p.setOpacity(a);
        p.translate(q.x, q.y);
        p.rotate(q.rot * 180.0 / M_PI);
        p.setPen(Qt::NoPen);
        p.setBrush(q.col);
        p.drawRect(QRectF(-q.size / 2, -q.size / 2, q.size, q.size * 1.7));
        p.restore();
    }
    for (const FxPop &q : m_pops) {
        const double u = std::clamp(q.t / q.dur, 0.0, 1.0);
        const double a = u < 0.12 ? 1.0 : 1.0 - (u - 0.12) / 0.88;
        const double yy = q.y - 26.0 * easeOut(u);
        p.save();
        p.setOpacity(std::clamp(a, 0.0, 1.0));
        txt(p, q.text, q.x + 1.5, yy + 2.0, q.big ? 24 : 20, QColor(5, 8, 8, 230),
            QStringLiteral("Bahnschrift"), 900, Qt::AlignCenter, 0.8);
        txt(p, q.text, q.x, yy, q.big ? 24 : 20, q.col, QStringLiteral("Bahnschrift"), 900, Qt::AlignCenter, 0.8);
        if (q.big) {
            p.setPen(Qt::NoPen);
            p.setBrush(q.col);
            p.drawRect(QRectF(q.x - 44, yy + 6, 88, 2.5));
        }
        p.restore();
    }
    drawSpeedSides(p, jt);
    p.restore();  // 配对函数开头的 p.save()
}

void GameStage::drawSpeedSides(QPainter &p, double jt)
{
    double spd = 0.0;
    for (int i = 0; i < 4; ++i) {
        double bx = 640.0, by = 520.0, rot = 0.0, ls = 1.0;
        lanePoseAt(std::max(-0.5, jt), i, bx, by, rot, ls);
        spd += ls;
    }
    spd *= 0.25;
    const double top = 176.0, bot = 648.0, h = bot - top;
    const double r = std::clamp((spd - 0.85) / 1.15, 0.0, 1.0);
    const bool fast = spd > 1.03;
    const QColor base = fast ? QColor(255, 176, 84) : QColor(126, 186, 178);
    for (int side = 0; side < 2; ++side) {
        const double x = side == 0 ? 30.0 : 1250.0;
        p.setPen(Qt::NoPen);
        p.setBrush(QColor(5, 8, 8, 150));
        p.drawRoundedRect(QRectF(x - 5, top, 10, h), 5, 5);
        p.setBrush(fade(base, 0.22));
        p.drawRoundedRect(QRectF(x - 5, top, 10, h), 5, 5);
        // 填充自下而上，长度代表当前流速（1.0 居中，加速变长并发暖，减速变短偏冷）
        const double fh = std::max(10.0, h * r);
        QLinearGradient fg(x, bot, x, bot - fh);
        fg.setColorAt(0.0, fade(base, 0.25));
        fg.setColorAt(1.0, fade(base, 0.95));
        p.setBrush(fg);
        p.drawRoundedRect(QRectF(x - 3.2, bot - fh, 6.4, fh), 3.2, 3.2);
        // 流动刻度：速度越快流得越快越亮
        const double gap = 34.0;
        const double flow = std::fmod(jt * (60.0 + 150.0 * spd), gap);
        const int n = int(h / gap) + 2;
        for (int k = 0; k < n; ++k) {
            const double yy = bot - flow - k * gap;
            if (yy < top + 4 || yy > bot - 2) continue;
            const double a = std::clamp((yy - top) / h, 0.0, 1.0) * (fast ? 0.85 : 0.50);
            p.setPen(QPen(fade(base, a), 2.0, Qt::SolidLine, Qt::RoundCap));
            p.drawLine(QPointF(x - 8, yy), QPointF(x + 8, yy));
        }
        p.setPen(QPen(fade(base, 0.65), 1.2));
        p.setBrush(Qt::NoBrush);
        p.drawRoundedRect(QRectF(x - 5, top, 10, h), 5, 5);
        txt(p, QStringLiteral("×") + QString::number(spd, 'f', 2), x, top - 16, 14, fade(base, 0.95),
            QStringLiteral("Bahnschrift"), 700, Qt::AlignCenter);
    }
}

void GameStage::drawHud(QPainter &p, double jt)
{
    // Top shade
    QLinearGradient tg(0, 0, 0, 116);
    tg.setColorAt(0.0, QColor(4, 7, 7, 220));
    tg.setColorAt(1.0, QColor(4, 7, 7, 0));
    p.fillRect(QRectF(0, 0, 1280, 116), tg);

    // Progress bar
    const double prog = std::clamp(jt / std::max(1.0, m_chart.duration), 0.0, 1.0);
    p.setPen(Qt::NoPen);
    p.setBrush(QColor(232, 242, 235, 36));
    p.drawRect(QRectF(0, 0, 1280, 5));
    p.setBrush(kGold);
    p.drawRect(QRectF(0, 0, 1280 * prog, 5));
    p.setBrush(QColor(232, 242, 235, 89));
    for (int k = 1; k < 10; ++k) p.drawRect(QRectF(1280.0 * k / 10.0, 0, 1, 8));
    p.setBrush(kGold);
    p.drawRect(QRectF(1280 * prog - 2, 0, 4, 11));

    // Track panel
    p.setBrush(QColor(7, 10, 10, 219));
    p.setPen(QPen(QColor(240, 244, 238, 56), 1.0));
    p.drawPath(chamfer(24, 18, 340, 70, 10));
    p.setPen(Qt::NoPen);
    p.setBrush(kGold);
    p.drawRect(QRectF(24, 18, 5, 70));
    txt(p, QStringLiteral("TRACK // RHYTHM STAGE"), 40, 36, 9.5, kGold, QStringLiteral("Consolas"), 700, Qt::AlignLeft | Qt::AlignBaseline, 0.4);
    txt(p, m_chart.title, 40, 57, 18, kWhite, QStringLiteral("Microsoft YaHei UI"), 800);
    {
        const QString sub = (m_chart.subtitle.isEmpty() ? m_chart.title : m_chart.subtitle)
                            + QStringLiteral("  ·  %1 BPM").arg(static_cast<int>(std::lround(m_chart.bpm)));
        const QFontMetricsF fm(fontOf(QStringLiteral("Consolas"), 10, 400));
        txt(p, fm.elidedText(sub, Qt::ElideRight, 308), 40, 75, 10, QColor(225, 234, 227, 166), QStringLiteral("Consolas"), 400);
    }
    {
        // 版号 + 当前难度 + 该档键数，游戏内常驻标注（v1.2.7）
        const bool hard = m_set.diff == QStringLiteral("hard");
        const QString dv = QStringLiteral("v1.2.7  ·  %1  ·  %2 键")
                               .arg(hard ? QStringLiteral("HARD // 困难") : QStringLiteral("STANDARD // 标准"))
                               .arg(m_chart.notesFor(m_set.diff).size());
        txt(p, dv, 40, 93, 10, fade(kGold, 0.92), QStringLiteral("Consolas"), 700);
    }

    // Score
    txt(p, QStringLiteral("SCORE // 得分"), 382, 34, 9.5, kGray, QStringLiteral("Microsoft YaHei UI"), 700);
    txt(p, fmtScoreComma(m_score), 380, 74, 38, kWhite, QStringLiteral("Bahnschrift"), 800, Qt::AlignLeft | Qt::AlignBaseline, 0.6);

    // Combo
    const double cx = 704.0;
    txt(p, QStringLiteral("CHAIN // 连击"), cx, 34, 9.5, kGray, QStringLiteral("Microsoft YaHei UI"), 700, Qt::AlignHCenter | Qt::AlignBaseline);
    const double cs = 1.0 + m_comboPop * 0.14;
    p.save();
    p.translate(cx, 78);
    p.scale(cs, cs);
    const QString comboTxt = m_combo > 0 ? QString::number(m_combo) : QStringLiteral("—");
    txt(p, comboTxt, 1.5, 2.0, 46, QColor(5, 8, 8, 217), QStringLiteral("Bahnschrift"), 900, Qt::AlignCenter, 1.0);
    txt(p, comboTxt, 0, 0, 46, m_combo >= 50 ? kGold : kWhite, QStringLiteral("Bahnschrift"), 900, Qt::AlignCenter, 1.0);
    p.restore();
    txt(p, m_combo > 0 ? QStringLiteral("MAX ") + QString::number(m_maxCombo) : QStringLiteral("STANDBY"),
        cx, 96, 10, QColor(220, 232, 224, 153), QStringLiteral("Consolas"), 700, Qt::AlignHCenter | Qt::AlignBaseline);

    // Accuracy
    txt(p, QStringLiteral("ACCURACY // 准确率"), 1188, 34, 9.5, kGray, QStringLiteral("Microsoft YaHei UI"), 700, Qt::AlignRight | Qt::AlignBaseline);
    const double acc = m_judged > 0 ? (m_weight / m_judged * 100.0) : 100.0;
    txt(p, QStringLiteral("%1%").arg(acc, 0, 'f', 2), 1188, 72, 33, kWhite, QStringLiteral("Bahnschrift"), 800, Qt::AlignRight | Qt::AlignBaseline);
    txt(p, QStringLiteral("P %1  G %2  M %3").arg(m_perfect).arg(m_good).arg(m_miss),
        1188, 93, 10.5, QColor(220, 232, 224, 184), QStringLiteral("Consolas"), 700, Qt::AlignRight | Qt::AlignBaseline);

    if (m_set.autoPlay) {
        p.setPen(Qt::NoPen);
        p.setBrush(fade(kGold, 0.92));
        p.drawRect(QRectF(382, 84, 150, 20));
        txt(p, QStringLiteral("AUTOPLAY DEMO // 自动演示"), 390, 98, 10, kInk, QStringLiteral("Microsoft YaHei UI"), 800);
    }

    // Pause button
    p.setBrush(QColor(8, 11, 11, 219));
    p.setPen(QPen(kGold, 1.6));
    p.drawPath(chamfer(1220, 18, 40, 40, 6));
    p.setPen(Qt::NoPen);
    p.setBrush(kWhite);
    p.drawRect(QRectF(1232, 28, 5, 20));
    p.drawRect(QRectF(1241, 28, 5, 20));

    // Bottom info
    const QString sec = m_chart.sectionName(std::max(0.0, jt));
    p.setPen(Qt::NoPen);
    p.setBrush(QColor(6, 9, 9, 184));
    p.drawRect(QRectF(24, 668, 292, 30));
    p.setBrush(kGold);
    p.drawRect(QRectF(24, 668, 4, 30));
    txt(p, QStringLiteral("SECTOR // ") + sec, 38, 688, 11, kWhite, QStringLiteral("Consolas"), 700);
    const bool vv = m_set.mv && videoOk();
    p.setBrush(vv ? kGold : kOrange);
    p.drawRect(QRectF(330, 682, 7, 7));
    txt(p, vv ? QStringLiteral("MV SYNC // LOCKED") : QStringLiteral("MV // FALLBACK"), 342, 689, 10,
        vv ? QColor(228, 236, 230, 209) : kOrange, QStringLiteral("Consolas"), 700);
    txt(p, fmtTime(jt) + QStringLiteral(" / ") + fmtTime(m_chart.duration), 1252, 689, 11,
        QColor(228, 236, 230, 209), QStringLiteral("Consolas"), 700, Qt::AlignRight | Qt::AlignBaseline);
}

void GameStage::drawCountdown(QPainter &p, double raw)
{
    if (raw >= 0.0) return;
    const double total = m_countdownTotal;
    const double left = -raw;
    const double elapsed = std::clamp(total - left, 0.0, total);
    p.fillRect(QRectF(0, 0, 1280, 720), QColor(4, 7, 7, 118));
    const int idx = std::min(3, static_cast<int>(elapsed / 0.6));
    static const QString labels[4] = {QStringLiteral("MV SYNC // STANDBY"), QStringLiteral("03"), QStringLiteral("02"), QStringLiteral("01")};
    const double frac = std::fmod(elapsed, 0.6) / 0.6;
    const double a = frac > 0.78 ? (1.0 - frac) / 0.22 : 1.0;
    const double sc = 1.18 - 0.18 * easeOut(frac);

    const double bx = 640 - 190, by = 720 * 0.24 - 70, bw = 380, bh = 170;
    p.setPen(QPen(kGold, 2.5));
    p.setBrush(Qt::NoBrush);
    const double cx[2] = {bx, bx + bw};
    const double cy[2] = {by, by + bh};
    const double dx[2] = {30, -30};
    const double dy[2] = {26, -26};
    for (int sx = 0; sx < 2; ++sx) {
        for (int sy = 0; sy < 2; ++sy) {
            const double X = cx[sx], Y = cy[sy];
            p.drawLine(QPointF(X + dx[sx], Y), QPointF(X, Y));
            p.drawLine(QPointF(X, Y), QPointF(X, Y + dy[sy]));
        }
    }

    p.save();
    p.setOpacity(std::clamp(a, 0.0, 1.0));
    if (idx == 0) {
        txt(p, QStringLiteral("MV SYNC // 准备同步"), 640, 720 * 0.24 + 10, 28, kWhite,
            QStringLiteral("Microsoft YaHei UI"), 800, Qt::AlignCenter);
        txt(p, QStringLiteral("DECODING AUDIO CLOCK"), 640, 720 * 0.24 + 40, 12, kGold,
            QStringLiteral("Consolas"), 700, Qt::AlignCenter);
    } else {
        p.save();
        p.translate(640, 720 * 0.24 + 26);
        p.scale(sc, sc);
        txt(p, labels[idx], 0, 0, 116, kGold, QStringLiteral("Bahnschrift"), 900, Qt::AlignCenter, 2.0);
        p.restore();
    }
    p.restore();

    p.setPen(Qt::NoPen);
    p.setBrush(QColor(240, 244, 238, 61));
    p.drawRect(QRectF(490, 720 * 0.24 + 92, 300, 3));
    p.setBrush(kGold);
    p.drawRect(QRectF(490, 720 * 0.24 + 92, 300 * elapsed / total, 3));
    txt(p, QStringLiteral("D  F  J  K  ·  TAP / HOLD / FLICK / DRAG  ·  长条按住时再点按接白环 DRAG"), 640, 720 * 0.24 + 132, 13, kWhite,
        QStringLiteral("Consolas"), 700, Qt::AlignCenter, 0.6);
    txt(p, m_chart.title + QStringLiteral("  —  STAGE 01"), 640, 720 - 64, 16, QColor(240, 244, 238, 204),
        QStringLiteral("Microsoft YaHei UI"), 700, Qt::AlignCenter);
}

void GameStage::drawPausedDim(QPainter &p)
{
    p.fillRect(QRectF(0, 0, 1280, 720), QColor(4, 7, 7, 150));
}