#pragma once

#include <QColor>
#include <QFont>
#include <QFontMetricsF>
#include <QPainter>
#include <QPainterPath>
#include <QPen>
#include <QPointF>
#include <QRectF>
#include <QString>
#include <algorithm>
#include <cmath>

// 新页面共用视觉零件（ENDFIELD / 蓝图方格 / 黄色高亮）。HomePage、ResultPage、GameStage
// 仍保留各自的历史实现，新页面统一走这里，避免再复制一份。
namespace Ui {

inline const QColor kInk(10, 13, 12);
inline const QColor kGold(228, 255, 63);
inline const QColor kPaper(243, 245, 239);
inline const QColor kCard(255, 255, 252);
inline const QColor kDim(110, 122, 112);
inline const QColor kCyan(68, 190, 214);
inline const QColor kOrange(230, 110, 40);
inline const QColor kGreen(77, 122, 0);

inline QFont fontOf(const QString &family, double px, int weight, double spacing = 0.0)
{
    QFont f(family);
    f.setPixelSize(std::max(6, static_cast<int>(std::lround(px))));
    f.setWeight(static_cast<QFont::Weight>(weight));
    if (spacing != 0.0) f.setLetterSpacing(QFont::AbsoluteSpacing, spacing);
    return f;
}

inline void txt(QPainter &p, const QString &s, double x, double y, double px, const QColor &c,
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

inline QPainterPath chamfer(double x, double y, double w, double h, double c)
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

inline void paperBg(QPainter &p, double W, double H)
{
    p.fillRect(QRectF(0, 0, W, H), kPaper);
    p.setPen(QPen(QColor(10, 13, 12, 12), 1.0));
    for (double x = 0; x <= W; x += 48) p.drawLine(QPointF(x, 0), QPointF(x, H));
    for (double y = 0; y <= H; y += 48) p.drawLine(QPointF(0, y), QPointF(W, y));
}

inline void headerBar(QPainter &p, double W, const QString &left, const QString &right)
{
    p.setPen(Qt::NoPen);
    p.setBrush(kInk);
    p.drawRect(QRectF(0, 0, W, 38));
    p.setBrush(kGold);
    p.drawRect(QRectF(24, 13, 12, 12));
    txt(p, left, 48, 24, 11, kGold, QStringLiteral("Consolas"), 700, Qt::AlignLeft | Qt::AlignBaseline, 0.6);
    double slashRight = W - 320;
    if (!right.isEmpty()) {
        txt(p, right, W - 24, 24, 10.5, QColor(240, 244, 238, 190), QStringLiteral("Consolas"), 500,
            Qt::AlignRight | Qt::AlignBaseline, 0.3);
        const double tw = QFontMetricsF(fontOf(QStringLiteral("Consolas"), 10.5, 500, 0.3)).horizontalAdvance(right);
        slashRight = W - 24 - tw - 18;
    }
    if (slashRight - 26 > 220) {
        p.setBrush(kGold);
        QPolygonF slash;
        slash << QPointF(slashRight - 26, 0) << QPointF(slashRight, 0) << QPointF(slashRight - 14, 38)
              << QPointF(slashRight - 40, 38);
        p.drawPolygon(slash);
    }
}

inline QString fmtScore(double v)
{
    const long long n = static_cast<long long>(std::floor(v + 0.5));
    QString d = QString::number(n);
    for (int i = d.size() - 3; i > 0; i -= 3) d.insert(i, QLatin1Char(','));
    return d;
}

inline QString rankColorName(const QString &r)
{
    if (r == QStringLiteral("φ")) return QStringLiteral("gold");
    if (r == QStringLiteral("S")) return QStringLiteral("gold");
    if (r == QStringLiteral("A")) return QStringLiteral("cyan");
    if (r == QStringLiteral("B") || r == QStringLiteral("C")) return QStringLiteral("dim");
    return QStringLiteral("orange");
}

inline QColor rankColor(const QString &r)
{
    if (r == QStringLiteral("φ") || r == QStringLiteral("S") || r == QStringLiteral("A")) return kGold;
    if (r == QStringLiteral("B") || r == QStringLiteral("C")) return kDim;
    return kOrange;
}

} // namespace Ui