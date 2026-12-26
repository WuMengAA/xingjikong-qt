// 写谱器（PhiEdit 风格）实现：EditorPreview（上方四轨预览）+ EditorTimeline（下方时间轴）
// + ChartEditorPage 装配与存档逻辑。全部自绘走 QPainter（与 GameStagePaint 同口径），
// 工具条 / 下拉框 / 按钮用 ElaWidgetTools-Plus 原生控件。
#include "ChartEditor.h"

#include "UiStyle.h"

#include "ElaComboBox.h"
#include "ElaPushButton.h"
#include "ElaText.h"

#include <QAudioOutput>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QHBoxLayout>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QKeyEvent>
#include <QLabel>
#include <QMediaPlayer>
#include <QMouseEvent>
#include <QPainter>
#include <QPainterPath>
#include <QTimer>
#include <QVBoxLayout>
#include <QWheelEvent>
#include <algorithm>
#include <cmath>

namespace {

const QColor kPanel(12, 18, 16);
const QColor kRuler(22, 30, 27);
const QColor kLaneA(14, 21, 19);
const QColor kLaneB(10, 16, 14);
const QColor kFlick(255, 208, 72);

QColor noteColor(const QString &type)
{
    if (type == QStringLiteral("flick")) return kFlick;
    if (type == QStringLiteral("drag")) return Ui::kCyan;
    return Ui::kGold;
}

QString typeLabel(const QString &type)
{
    if (type == QStringLiteral("hold")) return QStringLiteral("HOLD  //  长条");
    if (type == QStringLiteral("flick")) return QStringLiteral("FLICK  //  轻扫");
    if (type == QStringLiteral("drag")) return QStringLiteral("DRAG  //  拖拽");
    return QStringLiteral("TAP  //  点击");
}

QString fmtClock(double t)
{
    if (t < 0) t = 0;
    const int m = int(t) / 60;
    const double s = t - m * 60;
    return QStringLiteral("%1:%2").arg(m, 2, 10, QLatin1Char('0')).arg(s, 5, 'f', 1, QLatin1Char('0'));
}

// 顶栏：ENDFIELD 页头（38 px）
class EditorHeaderBar : public QWidget
{
public:
    explicit EditorHeaderBar(ChartEditorPage *ed, QWidget *parent = nullptr) : QWidget(parent), m_ed(ed)
    {
        setFixedHeight(38);
    }

protected:
    void paintEvent(QPaintEvent *) override
    {
        QPainter p(this);
        const QString right = QStringLiteral("PHI-STYLE 4K EDITOR  ·  %1").arg(m_ed->diff().toUpper());
        Ui::headerBar(p, width(), QStringLiteral("CHART STUDIO // 写谱"), right);
    }

private:
    ChartEditorPage *m_ed = nullptr;
};

} // namespace

// ── 上方：四轨实时预览 ───────────────────────────────────────────────────────
class EditorPreview : public QWidget
{
public:
    explicit EditorPreview(ChartEditorPage *ed, QWidget *parent = nullptr) : QWidget(parent), m_ed(ed)
    {
        setMinimumWidth(340);
        setSizePolicy(QSizePolicy::Expanding, QSizePolicy::Expanding);
    }

protected:
    void paintEvent(QPaintEvent *) override
    {
        QPainter p(this);
        p.setRenderHint(QPainter::Antialiasing, true);
        const double W = width(), H = height();
        QPainterPath panel;
        panel.addRoundedRect(QRectF(0.5, 0.5, W - 1, H - 1), 14, 14);
        p.fillPath(panel, kPanel);
        p.save();
        p.setClipPath(panel);
        // 蓝图细网格
        p.setPen(QPen(QColor(228, 255, 63, 14), 1));
        for (double x = 0; x < W; x += 36) p.drawLine(QPointF(x, 0), QPointF(x, H));
        for (double y = 0; y < H; y += 36) p.drawLine(QPointF(0, y), QPointF(W, y));

        const double top = 40, bottom = 46;
        const double fieldW = qMin(W - 56, 400.0);
        const double fx = (W - fieldW) / 2.0;
        const double laneW = fieldW / 4.0;
        const double hitY = H - 70;
        const double pxPerSec = 250.0;
        const double t0 = m_ed->m_time;
        auto yOf = [&](double t) { return hitY - (t - t0) * pxPerSec; };

        // 轨道底板
        for (int l = 0; l < 4; ++l) {
            const QRectF lr(fx + l * laneW, top, laneW, hitY - top);
            p.fillRect(lr, l % 2 ? QColor(255, 255, 255, 4) : QColor(255, 255, 255, 7));
            p.setPen(QPen(QColor(255, 255, 255, 26), 1));
            p.drawLine(QPointF(fx + l * laneW, top), QPointF(fx + l * laneW, hitY));
        }
        p.setPen(QPen(QColor(255, 255, 255, 26), 1));
        p.drawLine(QPointF(fx + 4 * laneW, top), QPointF(fx + 4 * laneW, hitY));
        // 键位提示
        const QString keys[4] = {QStringLiteral("D"), QStringLiteral("F"), QStringLiteral("J"), QStringLiteral("K")};
        for (int l = 0; l < 4; ++l)
            Ui::txt(p, keys[l], fx + (l + 0.5) * laneW, top - 12, 10, QColor(228, 236, 230, 130),
                    QStringLiteral("Consolas"), 700, Qt::AlignHCenter | Qt::AlignBaseline);

        // 拍线（从命中线向上看未来 1.6 s）
        const double beat = m_ed->beatSec();
        const double ph = m_ed->m_chart.phase;
        const double lookAhead = (hitY - top) / pxPerSec;
        const long long k0 = static_cast<long long>(std::floor((t0 - ph) / beat));
        for (long long k = k0 - 1; k < k0 + static_cast<long long>(lookAhead / beat) + 3; ++k) {
            const double t = ph + k * beat;
            if (t < t0 - 0.05) continue;
            const double y = yOf(t);
            if (y < top || y > hitY + 1) continue;
            const bool bar = (k % 4) == 0;
            p.setPen(QPen(bar ? QColor(228, 255, 63, 78) : QColor(255, 255, 255, 20), bar ? 1.4 : 1.0));
            p.drawLine(QPointF(fx, y), QPointF(fx + 4 * laneW, y));
        }

        // 音符（当前时刻之后才画；已越过的直接不显示）
        for (int i = 0; i < m_ed->m_notes.size(); ++i) {
            const ChartNote &n = m_ed->m_notes[i];
            const QColor c = noteColor(n.type);
            const double lx = fx + n.lane * laneW;
            if (n.type == QStringLiteral("hold")) {
                const double yHead = yOf(n.t), yTail = yOf(n.t + qMax(0.05, n.dur));
                if (yHead < top - 10) continue;
                const QRectF r(lx + laneW * 0.22, yTail - 4, laneW * 0.56, qMax(8.0, yHead - yTail) + 8);
                p.setPen(QPen(QColor(10, 13, 12, 200), 1.5));
                p.setBrush(QColor(228, 255, 63, 120));
                p.drawRoundedRect(r, 4, 4);
                p.setPen(Qt::NoPen);
                p.setBrush(c);
                p.drawRoundedRect(QRectF(r.x(), yHead - 4, r.width(), 8), 3, 3);
                continue;
            }
            const double y = yOf(n.t);
            if (y < top - 14 || y > hitY + 10) continue;
            const double w = laneW * (n.type == QStringLiteral("drag") ? 0.30 : 0.62);
            const double h = n.type == QStringLiteral("drag") ? 10 : 14;
            const QRectF r(lx + (laneW - w) / 2.0, y - h / 2.0, w, h);
            p.setPen(QPen(QColor(10, 13, 12, 200), 1.2));
            p.setBrush(c);
            p.drawRoundedRect(r, 3, 3);
            if (n.type == QStringLiteral("flick")) {
                p.setPen(QPen(Ui::kInk, 1.6));
                p.drawLine(QPointF(r.center().x() - 4, r.center().y() + 2), QPointF(r.center().x(), r.center().y() - 3));
                p.drawLine(QPointF(r.center().x(), r.center().y() - 3), QPointF(r.center().x() + 4, r.center().y() + 2));
            }
        }

        // 命中线
        p.setPen(QPen(Ui::kGold, 2.2));
        p.drawLine(QPointF(fx - 10, hitY), QPointF(fx + 4 * laneW + 10, hitY));
        p.setPen(QPen(QColor(228, 255, 63, 70), 1));
        p.drawLine(QPointF(fx - 6, hitY + 5), QPointF(fx + 4 * laneW + 6, hitY + 5));

        // 角标
        Ui::txt(p, QStringLiteral("PREVIEW // 实时预览"), 16, 24, 10.5, Ui::kGold, QStringLiteral("Consolas"), 700,
                Qt::AlignLeft | Qt::AlignBaseline, 0.6);
        Ui::txt(p, QStringLiteral("%1 / %2").arg(fmtClock(t0), fmtClock(m_ed->m_chart.duration)), W - 16, 24, 11,
                QColor(240, 244, 238, 220), QStringLiteral("Consolas"), 700, Qt::AlignRight | Qt::AlignBaseline);
        Ui::txt(p, m_ed->m_chart.sectionName(t0), 16, H - 16, 10, QColor(240, 244, 238, 140),
                QStringLiteral("Consolas"), 600, Qt::AlignLeft | Qt::AlignBaseline, 0.4);
        Ui::txt(p, QStringLiteral("%1 BPM · 16TH GRID").arg(int(std::lround(m_ed->m_chart.bpm))), W - 16, H - 16, 10,
                QColor(240, 244, 238, 140), QStringLiteral("Consolas"), 600, Qt::AlignRight | Qt::AlignBaseline, 0.4);
        p.restore();
    }

private:
    ChartEditorPage *m_ed = nullptr;
};

// ── 下方：四轨时间轴（可编辑主体）──────────────────────────────────────────
class EditorTimeline : public QWidget
{
public:
    explicit EditorTimeline(ChartEditorPage *ed, QWidget *parent = nullptr) : QWidget(parent), m_ed(ed)
    {
        setFocusPolicy(Qt::NoFocus);
        setMouseTracking(true);
        setMinimumHeight(230);
        setMaximumHeight(300);
    }

    double m_dragEdge = -1.0;   // 拖动开始时命中的「长条右缘」x，用来判断 Resize 命中

protected:
    // ── 坐标换算 ──
    double rulerH() const { return 26.0; }
    double xOf(double t) const { return (t - m_ed->m_viewStart) * m_ed->m_pxPerSec; }
    double tAt(double x) const { return m_ed->m_viewStart + x / m_ed->m_pxPerSec; }
    double laneH() const { return qMax(10.0, (height() - rulerH()) / 4.0); }
    int laneAt(double y) const
    {
        if (y < rulerH()) return -1;
        return std::clamp(int((y - rulerH()) / laneH()), 0, 3);
    }
    QRectF noteRect(int i) const
    {
        const ChartNote &n = m_ed->m_notes[i];
        const double x0 = xOf(n.t);
        const double x1 = (n.type == QStringLiteral("hold")) ? xOf(n.t + qMax(0.05, n.dur)) : x0;
        const double lh = laneH();
        const double y = rulerH() + n.lane * lh + lh * 0.20;
        const double h = lh * 0.60;
        double w = (n.type == QStringLiteral("hold")) ? qMax(14.0, x1 - x0) : 16.0;
        if (n.type == QStringLiteral("drag")) w = 12.0;
        return QRectF(x0, y, w, h);
    }
    int hitTest(const QPointF &pos) const
    {
        for (int i = m_ed->m_notes.size() - 1; i >= 0; --i) {
            const QRectF r = noteRect(i);
            if (r.adjusted(-5, -3, 5, 3).contains(pos)) return i;
        }
        return -1;
    }

    void paintEvent(QPaintEvent *) override
    {
        QPainter p(this);
        p.setRenderHint(QPainter::Antialiasing, true);
        const double W = width(), H = height();
        QPainterPath panel;
        panel.addRoundedRect(QRectF(0.5, 0.5, W - 1, H - 1), 12, 12);
        p.fillPath(panel, kPanel);
        p.save();
        p.setClipPath(panel);

        // 四轨底板
        for (int l = 0; l < 4; ++l) {
            const QRectF lr(0, rulerH() + l * laneH(), W, laneH());
            p.fillRect(lr, l % 2 ? kLaneA : kLaneB);
            Ui::txt(p, QStringLiteral("L%1").arg(l + 1), 6, lr.center().y(), 8.5, QColor(228, 236, 230, 70),
                    QStringLiteral("Consolas"), 700, Qt::AlignLeft | Qt::AlignVCenter);
        }
        // 标尺底
        p.fillRect(QRectF(0, 0, W, rulerH()), kRuler);

        // 拍线 / 小节线 / 段落名
        const double beat = m_ed->beatSec();
        const double ph = m_ed->m_chart.phase;
        const double vStart = m_ed->m_viewStart;
        const double vEnd = vStart + W / m_ed->m_pxPerSec;
        const long long k0 = static_cast<long long>(std::floor((vStart - ph) / beat)) - 1;
        const long long k1 = static_cast<long long>(std::ceil((vEnd - ph) / beat)) + 1;
        const int sub = qBound(2, m_ed->m_snapDiv, 32);
        for (long long k = k0; k <= k1; ++k) {
            const double t = ph + k * beat;
            if (t < 0) continue;
            const double x = xOf(t);
            if (x < -2 || x > W + 2) continue;
            const bool bar = (k % 4) == 0;
            if (bar) {
                p.setPen(QPen(QColor(228, 255, 63, 95), 1.4));
                p.drawLine(QPointF(x, 0), QPointF(x, H));
                Ui::txt(p, QStringLiteral("BAR %1").arg(k / 4 + 1), x + 5, 17, 9.5, QColor(228, 255, 63, 210),
                        QStringLiteral("Consolas"), 700, Qt::AlignLeft | Qt::AlignBaseline, 0.4);
            } else {
                p.setPen(QPen(QColor(255, 255, 255, 26), 1.0));
                p.drawLine(QPointF(x, rulerH()), QPointF(x, H));
            }
            // 吸附细分线
            if (m_ed->m_pxPerSec * beat / sub >= 5.0) {
                for (int s = 1; s < sub; ++s) {
                    const double ts = t + s * beat / sub;
                    if (ts < 0) continue;
                    const double xs = xOf(ts);
                    p.setPen(QPen(QColor(255, 255, 255, bar ? 15 : 9), 1.0));
                    p.drawLine(QPointF(xs, bar ? rulerH() : H - 8), QPointF(xs, H));
                }
            }
        }
        for (const ChartSection &s : m_ed->m_chart.sections) {
            const double x = xOf(s.start);
            if (x < -80 || x > W + 20) continue;
            p.setPen(QPen(Ui::kCyan, 1.5, Qt::DashLine));
            p.drawLine(QPointF(x, 0), QPointF(x, H));
            Ui::txt(p, s.name, x + 6, rulerH() + 4, 9, QColor(77, 217, 232, 220), QStringLiteral("Consolas"), 700,
                    Qt::AlignLeft | Qt::AlignTop, 0.3);
        }

        // 音符
        for (int i = 0; i < m_ed->m_notes.size(); ++i) {
            const ChartNote &n = m_ed->m_notes[i];
            const QRectF r = noteRect(i);
            if (r.right() < -20 || r.left() > W + 20) continue;
            const QColor c = noteColor(n.type);
            const bool sel = (i == m_ed->m_selected);
            if (n.type == QStringLiteral("hold")) {
                p.setPen(QPen(QColor(10, 13, 12, 230), 1.4));
                p.setBrush(QColor(228, 255, 63, 105));
                p.drawRoundedRect(r, 5, 5);
                p.setPen(Qt::NoPen);
                p.setBrush(c);
                p.drawRoundedRect(QRectF(r.x(), r.y(), 8, r.height()), 3, 3);            // 头
                p.setBrush(QColor(228, 255, 63, 230));
                p.drawRoundedRect(QRectF(r.right() - 7, r.y() + 2, 6, r.height() - 4), 2, 2); // 尾把手
            } else {
                p.setPen(QPen(QColor(10, 13, 12, 230), 1.2));
                p.setBrush(c);
                p.drawRoundedRect(r, n.type == QStringLiteral("drag") ? 5 : 3, n.type == QStringLiteral("drag") ? 5 : 3);
                if (n.type == QStringLiteral("flick")) {
                    p.setPen(QPen(Ui::kInk, 1.6));
                    p.drawLine(QPointF(r.x() + 4, r.bottom() - 4), QPointF(r.center().x(), r.y() + 3));
                    p.drawLine(QPointF(r.center().x(), r.y() + 3), QPointF(r.right() - 4, r.bottom() - 4));
                }
            }
            if (sel) {
                p.setPen(QPen(Qt::white, 2.0));
                p.setBrush(Qt::NoBrush);
                p.drawRoundedRect(r.adjusted(-2.5, -2.5, 2.5, 2.5), 5, 5);
            }
        }

        // 播放头
        const double px = xOf(m_ed->m_time);
        if (px >= -10 && px <= W + 10) {
            p.setPen(QPen(Ui::kGold, 2.0));
            p.drawLine(QPointF(px, 0), QPointF(px, H));
            QPolygonF tri;
            tri << QPointF(px - 6, 0) << QPointF(px + 6, 0) << QPointF(px, 9);
            p.setPen(Qt::NoPen);
            p.setBrush(Ui::kGold);
            p.drawPolygon(tri);
        }
        p.restore();
        p.setPen(QPen(QColor(255, 255, 255, 22), 1));
        p.setBrush(Qt::NoBrush);
        p.drawPath(panel);
    }

    void mousePressEvent(QMouseEvent *e) override
    {
        const QPointF pos = e->position();
        if (e->button() == Qt::LeftButton && pos.y() < rulerH()) {
            m_scrub = true;
            m_ed->stopPlayback();
            m_ed->setTime(std::clamp(tAt(pos.x()), 0.0, m_ed->m_chart.duration));
            return;
        }
        if (e->button() == Qt::MiddleButton || (e->button() == Qt::LeftButton && e->modifiers() & Qt::AltModifier)) {
            m_panning = true;
            m_panStartX = pos.x();
            m_panViewStart = m_ed->m_viewStart;
            return;
        }
        if (e->button() == Qt::LeftButton) {
            const int idx = hitTest(pos);
            if (idx >= 0) {
                m_ed->m_selected = idx;
                m_dragIdx = idx;
                m_snapBefore = m_ed->m_notes;
                m_dragOrig = m_ed->m_notes[idx];
                m_dragPressT = tAt(pos.x());
                const QRectF r = noteRect(idx);
                const bool hold = m_ed->m_notes[idx].type == QStringLiteral("hold");
                m_dragMode = (hold && pos.x() >= r.right() - 10) ? DragMode::Resize : DragMode::Move;
                m_dragChanged = false;
                update();
                m_ed->refreshInfo();
            } else {
                // 空白左键：拖动画布平移（PhiEdit 手感），不改变选择直到松手确认没拖
                m_panning = true;
                m_panStartX = pos.x();
                m_panViewStart = m_ed->m_viewStart;
                m_mayDeselect = true;
            }
        }
    }

    void mouseMoveEvent(QMouseEvent *e) override
    {
        const QPointF pos = e->position();
        if (m_scrub) {
            m_ed->setTime(std::clamp(tAt(pos.x()), 0.0, m_ed->m_chart.duration));
            return;
        }
        if (m_panning) {
            const double dx = pos.x() - m_panStartX;
            if (std::abs(dx) > 3) m_mayDeselect = false;
            const double span = width() / m_ed->m_pxPerSec;
            const double maxStart = qMax(0.0, m_ed->m_chart.duration - span * 0.25);
            m_ed->m_viewStart = std::clamp(m_panViewStart - dx / m_ed->m_pxPerSec, 0.0, maxStart);
            update();
            m_ed->m_preview->update();
            return;
        }
        if (m_dragIdx >= 0 && m_dragIdx < m_ed->m_notes.size()) {
            ChartNote &n = m_ed->m_notes[m_dragIdx];
            if (m_dragMode == DragMode::Move) {
                const double dt = tAt(pos.x()) - m_dragPressT;
                n.t = std::max(0.0, m_ed->snapTime(m_dragOrig.t + dt));
                n.lane = std::clamp(laneAt(pos.y()), 0, 3);
            } else {
                const double newEndRaw = std::max(n.t + m_ed->stepSec(), tAt(pos.x()));
                const double snappedEnd = m_ed->snapTime(newEndRaw);
                const double step = m_ed->stepSec();
                double dur = std::max(step, snappedEnd - n.t);
                dur = std::max(step, std::round((dur - m_ed->beatSec() * 0) / step) * step);
                n.dur = dur;
            }
            if (n.t != m_dragOrig.t || n.lane != m_dragOrig.lane || std::abs(n.dur - m_dragOrig.dur) > 1e-9)
                m_dragChanged = true;
            update();
            m_ed->m_preview->update();
            m_ed->refreshInfo();
        }
    }

    void mouseReleaseEvent(QMouseEvent *e) override
    {
        if (m_scrub) {
            m_scrub = false;
            return;
        }
        if (m_panning) {
            m_panning = false;
            if (m_mayDeselect) {
                m_ed->m_selected = -1;
                m_ed->refreshInfo();
                update();
            }
            m_mayDeselect = false;
            return;
        }
        if (m_dragIdx >= 0) {
            if (m_dragChanged) {
                m_ed->m_undo.append(m_snapBefore);
                m_ed->m_redo.clear();
                m_ed->m_dirty = true;
            }
            m_dragIdx = -1;
            m_dragChanged = false;
            m_ed->refreshInfo();
            update();
        }
        Q_UNUSED(e);
    }

    void mouseDoubleClickEvent(QMouseEvent *e) override
    {
        if (e->button() != Qt::LeftButton) return;
        const QPointF pos = e->position();
        const int lane = laneAt(pos.y());
        if (lane < 0) return;
        if (hitTest(pos) >= 0) return;   // 双击已有音符 = 不新增
        m_ed->pushUndo();
        ChartNote n;
        n.t = m_ed->snapTime(std::max(0.0, tAt(pos.x())));
        n.lane = lane;
        n.type = m_ed->m_toolType;
        n.dur = (n.type == QStringLiteral("hold")) ? m_ed->beatSec() : 0.0;
        m_ed->m_notes.append(n);
        m_ed->m_selected = m_ed->m_notes.size() - 1;
        m_ed->m_dirty = true;
        m_ed->refreshInfo();
        update();
        m_ed->m_preview->update();
    }

    void contextMenuEvent(QContextMenuEvent *e) override
    {
        const int idx = hitTest(QPointF(e->pos()));
        if (idx >= 0) {
            m_ed->pushUndo();
            m_ed->m_notes.removeAt(idx);
            m_ed->m_selected = -1;
            m_ed->m_dirty = true;
            m_ed->refreshInfo();
            update();
            m_ed->m_preview->update();
            e->accept();
            return;
        }
        QWidget::contextMenuEvent(e);
    }

    void wheelEvent(QWheelEvent *e) override
    {
        const double delta = e->angleDelta().y();
        if (delta == 0) return;
        if (e->modifiers() & Qt::ShiftModifier) {
            const double span = width() / m_ed->m_pxPerSec;
            m_ed->m_viewStart = std::clamp(m_ed->m_viewStart - (delta / 120.0) * span * 0.22, 0.0,
                                           qMax(0.0, m_ed->m_chart.duration - span * 0.25));
        } else {
            const double cursorX = e->position().x();
            const double anchor = tAt(cursorX);
            const double factor = delta > 0 ? 1.18 : 1.0 / 1.18;
            m_ed->m_pxPerSec = std::clamp(m_ed->m_pxPerSec * factor, 36.0, 1400.0);
            m_ed->m_viewStart = std::max(0.0, anchor - cursorX / m_ed->m_pxPerSec);
        }
        update();
        m_ed->m_preview->update();
        e->accept();
    }

private:
    enum class DragMode { Move, Resize };
    ChartEditorPage *m_ed = nullptr;
    bool m_scrub = false;
    bool m_panning = false;
    bool m_mayDeselect = false;
    double m_panStartX = 0.0;
    double m_panViewStart = 0.0;
    int m_dragIdx = -1;
    DragMode m_dragMode = DragMode::Move;
    ChartNote m_dragOrig;
    double m_dragPressT = 0.0;
    bool m_dragChanged = false;
    QVector<ChartNote> m_snapBefore;
};

// ── ChartEditorPage ─────────────────────────────────────────────────────────
ChartEditorPage::ChartEditorPage(QWidget *parent) : QWidget(parent)
{
    setFocusPolicy(Qt::StrongFocus);
    auto *root = new QVBoxLayout(this);
    root->setContentsMargins(0, 0, 0, 0);
    root->setSpacing(0);
    root->addWidget(new EditorHeaderBar(this, this));

    auto makeElaBtn = [this](const QString &text, const QColor &bg) {
        auto *b = new ElaPushButton(text, this);
        b->setIsAccent(false);
        b->setCursor(Qt::PointingHandCursor);
        b->setLightDefaultColor(bg);
        b->setLightHoverColor(bg.lighter(112));
        b->setLightPressColor(bg.darker(110));
        b->setLightTextColor(bg.lightness() < 90 ? QColor(240, 244, 238) : Ui::kInk);
        QFont f = b->font();
        f.setPixelSize(12);
        f.setWeight(QFont::DemiBold);
        b->setFont(f);
        return b;
    };

    // ── 工具条 ──
    auto *bar = new QWidget(this);
    auto *barLay = new QHBoxLayout(bar);
    barLay->setContentsMargins(24, 10, 24, 8);
    barLay->setSpacing(8);
    auto addBarLabel = [&](const QString &t) {
        auto *l = new ElaText(t, 12, bar);
        barLay->addWidget(l);
    };
    addBarLabel(QStringLiteral("曲目"));
    m_songCombo = new ElaComboBox(bar);
    m_songCombo->setFixedHeight(34);
    m_songCombo->setMinimumWidth(200);
    barLay->addWidget(m_songCombo);
    m_diffCombo = new ElaComboBox(bar);
    m_diffCombo->setFixedHeight(34);
    m_diffCombo->addItem(QStringLiteral("STANDARD // 标准"));
    m_diffCombo->addItem(QStringLiteral("HARD // 困难"));
    barLay->addWidget(m_diffCombo);
    barLay->addSpacing(8);
    const QString toolTypes[4] = {QStringLiteral("tap"), QStringLiteral("hold"), QStringLiteral("flick"), QStringLiteral("drag")};
    const QString toolNames[4] = {QStringLiteral("TAP"), QStringLiteral("HOLD"), QStringLiteral("FLICK"), QStringLiteral("DRAG")};
    for (int i = 0; i < 4; ++i) {
        auto *b = makeElaBtn(toolNames[i], QColor(28, 34, 31));
        b->setFixedHeight(34);
        b->setMinimumWidth(64);
        connect(b, &QPushButton::clicked, this, [this, i, toolTypes] {
            m_toolType = toolTypes[i];
            updateToolButtons();
            refreshInfo();
        });
        barLay->addWidget(b);
        m_toolBtns.append(b);
    }
    barLay->addSpacing(8);
    addBarLabel(QStringLiteral("吸附"));
    m_snapCombo = new ElaComboBox(bar);
    m_snapCombo->setFixedHeight(34);
    m_snapCombo->addItem(QStringLiteral("1/4 拍"), 4);
    m_snapCombo->addItem(QStringLiteral("1/8 拍"), 8);
    m_snapCombo->addItem(QStringLiteral("1/16 拍"), 16);
    m_snapCombo->addItem(QStringLiteral("1/32 拍"), 32);
    m_snapCombo->setCurrentIndex(2);
    barLay->addWidget(m_snapCombo);
    auto *zoomOut = makeElaBtn(QStringLiteral("－"), QColor(28, 34, 31));
    auto *zoomIn = makeElaBtn(QStringLiteral("＋"), QColor(28, 34, 31));
    zoomOut->setFixedSize(34, 34);
    zoomIn->setFixedSize(34, 34);
    connect(zoomOut, &QPushButton::clicked, this, [this] {
        m_pxPerSec = std::clamp(m_pxPerSec / 1.25, 36.0, 1400.0);
        if (m_timeline) m_timeline->update();
        if (m_preview) m_preview->update();
    });
    connect(zoomIn, &QPushButton::clicked, this, [this] {
        m_pxPerSec = std::clamp(m_pxPerSec * 1.25, 36.0, 1400.0);
        if (m_timeline) m_timeline->update();
        if (m_preview) m_preview->update();
    });
    barLay->addWidget(zoomOut);
    barLay->addWidget(zoomIn);
    barLay->addStretch(1);
    root->addWidget(bar);

    // ── 中部：预览 + 右侧信息 ──
    auto *mid = new QWidget(this);
    auto *midLay = new QHBoxLayout(mid);
    midLay->setContentsMargins(24, 0, 24, 0);
    midLay->setSpacing(12);
    m_preview = new EditorPreview(this, mid);
    midLay->addWidget(m_preview, 1);
    auto *side = new QWidget(mid);
    side->setFixedWidth(244);
    auto *sideLay = new QVBoxLayout(side);
    sideLay->setContentsMargins(0, 0, 0, 0);
    sideLay->setSpacing(8);
    m_info = new QLabel(side);
    m_info->setWordWrap(true);
    m_info->setStyleSheet(QStringLiteral("background:#0C1210;color:#E4FF3F;border-radius:10px;padding:12px;"
                                         "font-family:Consolas;font-size:12px;"));
    sideLay->addWidget(m_info);
    m_selInfo = new QLabel(side);
    m_selInfo->setWordWrap(true);
    m_selInfo->setStyleSheet(QStringLiteral("background:#FFFFFC;color:#0A0D0C;border-radius:10px;padding:12px;"
                                            "font-family:'Microsoft YaHei UI';font-size:12px;"));
    sideLay->addWidget(m_selInfo);
    auto *hint = new QLabel(side);
    hint->setWordWrap(true);
    hint->setText(QStringLiteral("双击空白落键 · 拖动改时间/轨道\n长条右缘拖动改时长 · 右键删除\n滚轮缩放 · 按住空白拖动平移 · 点标尺定位\n空格播放 / Ctrl+Z 撤销 / Ctrl+S 保存\n方向键微调 · Del 删除 · Ctrl+C/V 复制粘贴"));
    hint->setStyleSheet(QStringLiteral("background:transparent;color:#5E6A62;font-size:11px;line-height:150%;"));
    sideLay->addWidget(hint);
    sideLay->addStretch(1);
    midLay->addWidget(side, 0);
    root->addWidget(mid, 1);

    // ── 时间轴 ──
    auto *tlWrap = new QWidget(this);
    auto *tlLay = new QVBoxLayout(tlWrap);
    tlLay->setContentsMargins(24, 8, 24, 0);
    m_timeline = new EditorTimeline(this, tlWrap);
    tlLay->addWidget(m_timeline);
    root->addWidget(tlWrap);

    // ── 底栏 ──
    auto *foot = new QWidget(this);
    auto *footLay = new QHBoxLayout(foot);
    footLay->setContentsMargins(24, 10, 24, 12);
    footLay->setSpacing(8);
    m_playBtn = makeElaBtn(QStringLiteral("PLAY // 播放 [SPACE]"), Ui::kGold);
    m_saveBtn = makeElaBtn(QStringLiteral("SAVE // 保存 [CTRL+S]"), Ui::kInk);
    m_testBtn = makeElaBtn(QStringLiteral("PLAYTEST // 试玩"), Ui::kCyan);
    m_undoBtn = makeElaBtn(QStringLiteral("UNDO"), QColor(28, 34, 31));
    m_redoBtn = makeElaBtn(QStringLiteral("REDO"), QColor(28, 34, 31));
    m_delBtn = makeElaBtn(QStringLiteral("DELETE"), Ui::kOrange);
    auto *backBtn = makeElaBtn(QStringLiteral("BACK // 返回"), QColor(28, 34, 31));
    for (ElaPushButton *b : {m_playBtn, m_saveBtn, m_testBtn, m_undoBtn, m_redoBtn, m_delBtn, backBtn}) {
        b->setFixedHeight(38);
        footLay->addWidget(b);
    }
    m_status = new ElaText(QString(), 12, foot);
    footLay->addWidget(m_status, 1);
    root->addWidget(foot);

    // ── 音频 / 播放时钟 ──
    m_audio = new QAudioOutput(this);
    m_audio->setVolume(0.8f);
    m_media = new QMediaPlayer(this);
    m_media->setAudioOutput(m_audio);
    m_tick = new QTimer(this);
    m_tick->setInterval(33);
    connect(m_tick, &QTimer::timeout, this, &ChartEditorPage::onTick);

    // ── 信号 ──
    connect(m_songCombo, QOverload<int>::of(&QComboBox::currentIndexChanged), this, [this](int) {
        if (m_loading) return;
        const QString id = m_songCombo->currentData().toString();
        if (!id.isEmpty()) emit songPicked(id, diff());
    });
    connect(m_diffCombo, QOverload<int>::of(&QComboBox::currentIndexChanged), this, [this](int idx) {
        if (m_loading) return;
        const QString d = idx == 1 ? QStringLiteral("hard") : QStringLiteral("standard");
        if (!m_song.id.isEmpty() && d != m_diff) emit songPicked(m_song.id, d);
    });
    connect(m_snapCombo, QOverload<int>::of(&QComboBox::currentIndexChanged), this, [this](int) {
        if (m_loading) return;
        m_snapDiv = qBound(4, m_snapCombo->currentData().toInt(), 32);
        if (m_timeline) m_timeline->update();
        refreshInfo();
    });
    connect(m_playBtn, &QPushButton::clicked, this, &ChartEditorPage::togglePlay);
    connect(m_saveBtn, &QPushButton::clicked, this, &ChartEditorPage::saveChart);
    connect(m_testBtn, &QPushButton::clicked, this, [this] {
        saveChart();
        if (!m_song.id.isEmpty()) emit playRequested(m_song.id, m_diff);
    });
    connect(m_undoBtn, &QPushButton::clicked, this, &ChartEditorPage::undo);
    connect(m_redoBtn, &QPushButton::clicked, this, &ChartEditorPage::redo);
    connect(m_delBtn, &QPushButton::clicked, this, &ChartEditorPage::deleteSelected);
    connect(backBtn, &QPushButton::clicked, this, &ChartEditorPage::backRequested);

    updateToolButtons();
    refreshInfo();
}

void ChartEditorPage::toast(const QString &text, bool warn)
{
    if (!m_status) return;
    m_status->setText(text);
    m_status->setStyleSheet(QStringLiteral("color:%1;").arg(warn ? Ui::kOrange.name() : Ui::kGreen.name()));
}

void ChartEditorPage::setSongs(const QVector<SongEntry> &songs, const QString &selectId)
{
    if (!m_songCombo) return;
    m_loading = true;
    const QSignalBlocker b(m_songCombo);
    m_songCombo->clear();
    int row = 0;
    for (int i = 0; i < songs.size(); ++i) {
        const SongEntry &s = songs[i];
        m_songCombo->addItem(QStringLiteral("%1  ·  %2").arg(s.title, s.builtin ? QStringLiteral("内置") : QStringLiteral("导入")), s.id);
        if (s.id == selectId) row = i;
    }
    if (m_songCombo->count() > 0) m_songCombo->setCurrentIndex(row);
    m_loading = false;
}

void ChartEditorPage::setSong(const SongEntry &song, const ChartData &chart, const QString &diff)
{
    m_loading = true;
    stopPlayback();
    m_song = song;
    m_chart = chart;
    m_diff = diff == QStringLiteral("hard") ? QStringLiteral("hard") : QStringLiteral("standard");
    m_notes = (m_diff == QStringLiteral("hard")) ? chart.hardNotes : chart.standardNotes;
    m_selected = -1;
    m_undo.clear();
    m_redo.clear();
    m_dirty = false;
    m_time = 0.0;
    m_viewStart = 0.0;
    m_pxPerSec = 220.0;

    // 同步下拉框选中项
    if (m_songCombo) {
        const QSignalBlocker b(m_songCombo);
        for (int i = 0; i < m_songCombo->count(); ++i) {
            if (m_songCombo->itemData(i).toString() == song.id) { m_songCombo->setCurrentIndex(i); break; }
        }
    }
    if (m_diffCombo) {
        const QSignalBlocker b(m_diffCombo);
        m_diffCombo->setCurrentIndex(m_diff == QStringLiteral("hard") ? 1 : 0);
    }

    // 试听音频：优先 MV 音轨，其次曲目目录里的常见音频文件
    const QString media = mediaPathFor(song);
    m_hasAudio = !media.isEmpty();
    m_media->stop();
    m_media->setSource(m_hasAudio ? QUrl::fromLocalFile(media) : QUrl());

    m_loading = false;
    refreshInfo();
    updateToolButtons();
    if (m_timeline) m_timeline->update();
    if (m_preview) m_preview->update();
}

QString ChartEditorPage::mediaPathFor(const SongEntry &song) const
{
    if (!song.mvPath.isEmpty() && QFileInfo::exists(song.mvPath)) return song.mvPath;
    if (!song.dir.isEmpty()) {
        for (const QString &n : {QStringLiteral("audio.mp3"), QStringLiteral("song.mp3"), QStringLiteral("audio.wav"),
                                 QStringLiteral("song.wav"), QStringLiteral("audio.m4a")}) {
            const QString p = QDir(song.dir).filePath(n);
            if (QFileInfo::exists(p)) return p;
        }
    }
    return QString();
}

double ChartEditorPage::snapTime(double t) const
{
    const double step = stepSec();
    const double ph = m_chart.phase;
    const double k = std::round((t - ph) / step);
    return std::max(0.0, ph + k * step);
}

void ChartEditorPage::pushUndo()
{
    m_undo.append(m_notes);
    if (m_undo.size() > 200) m_undo.removeFirst();
    m_redo.clear();
    m_dirty = true;
}

void ChartEditorPage::undo()
{
    if (m_undo.isEmpty()) return;
    m_redo.append(m_notes);
    m_notes = m_undo.takeLast();
    m_selected = -1;
    m_dirty = true;
    refreshInfo();
    if (m_timeline) m_timeline->update();
    if (m_preview) m_preview->update();
}

void ChartEditorPage::redo()
{
    if (m_redo.isEmpty()) return;
    m_undo.append(m_notes);
    m_notes = m_redo.takeLast();
    m_selected = -1;
    m_dirty = true;
    refreshInfo();
    if (m_timeline) m_timeline->update();
    if (m_preview) m_preview->update();
}

void ChartEditorPage::deleteSelected()
{
    if (m_selected < 0 || m_selected >= m_notes.size()) return;
    pushUndo();
    m_notes.removeAt(m_selected);
    m_selected = -1;
    refreshInfo();
    if (m_timeline) m_timeline->update();
    if (m_preview) m_preview->update();
}

void ChartEditorPage::setTime(double t)
{
    m_time = std::clamp(t, 0.0, qMax(0.1, m_chart.duration));
    if (m_timeline) m_timeline->update();
    if (m_preview) m_preview->update();
    refreshInfo();
}

void ChartEditorPage::updateViewForPlayhead()
{
    if (!m_timeline) return;
    const double span = m_timeline->width() / m_pxPerSec;
    if (m_time < m_viewStart + span * 0.12 || m_time > m_viewStart + span * 0.82) {
        m_viewStart = std::max(0.0, m_time - span * 0.25);
        m_timeline->update();
    }
}

void ChartEditorPage::togglePlay()
{
    if (m_playing) {
        stopPlayback();
        return;
    }
    if (m_time >= m_chart.duration - 0.05) m_time = 0.0;
    m_wallClock.restart();
    m_wallStart = m_time;
    if (m_hasAudio) {
        m_media->setPosition(qint64(m_time * 1000.0));
        m_media->play();
    }
    m_playing = true;
    m_tick->start();
    if (m_playBtn) m_playBtn->setText(QStringLiteral("PAUSE // 暂停 [SPACE]"));
}

void ChartEditorPage::stopPlayback()
{
    if (m_playing || (m_media && m_media->playbackState() == QMediaPlayer::PlayingState)) {
        m_playing = false;
        if (m_tick) m_tick->stop();
        if (m_media) m_media->pause();
        if (m_playBtn) m_playBtn->setText(QStringLiteral("PLAY // 播放 [SPACE]"));
    }
}

void ChartEditorPage::onTick()
{
    if (!m_playing) return;
    double t = m_wallStart + m_wallClock.elapsed() / 1000.0;
    if (m_hasAudio && m_media && m_media->playbackState() == QMediaPlayer::PlayingState
        && m_media->position() > 0) {
        t = m_media->position() / 1000.0;
    }
    if (t >= m_chart.duration) {
        m_time = m_chart.duration;
        stopPlayback();
        if (m_timeline) m_timeline->update();
        if (m_preview) m_preview->update();
        refreshInfo();
        return;
    }
    m_time = t;
    updateViewForPlayhead();
    if (m_timeline) m_timeline->update();
    if (m_preview) m_preview->update();
    refreshInfo();
}

void ChartEditorPage::updateToolButtons()
{
    for (int i = 0; i < m_toolBtns.size(); ++i) {
        const QString type = QStringList{QStringLiteral("tap"), QStringLiteral("hold"), QStringLiteral("flick"),
                                         QStringLiteral("drag")}.value(i);
        const bool active = (type == m_toolType);
        ElaPushButton *b = m_toolBtns[i];
        const QColor base = active ? noteColor(type) : QColor(28, 34, 31);
        b->setLightDefaultColor(base);
        b->setLightHoverColor(base.lighter(112));
        b->setLightPressColor(base.darker(112));
        b->setLightTextColor(active ? Ui::kInk : QColor(228, 236, 230));
    }
}

void ChartEditorPage::refreshInfo()
{
    if (!m_info) return;
    const double beat = beatSec();
    const double ph = m_chart.phase;
    const double pos = std::max(0.0, m_time - ph);
    const int bar = int(pos / (beat * 4)) + 1;
    const int beatInBar = int(std::fmod(pos, beat * 4) / beat) + 1;
    const double subPos = std::fmod(pos, beat) / stepSec();
    QString info = QStringLiteral("TIME    %1 / %2\n").arg(fmtClock(m_time), fmtClock(m_chart.duration));
    info += QStringLiteral("BAR     %1 · BEAT %2 · 1/%3\n").arg(bar, 2, 10, QLatin1Char('0')).arg(beatInBar).arg(qRound(subPos));
    info += QStringLiteral("BPM     %1   PHASE %2 s\n").arg(m_chart.bpm, 0, 'f', 2).arg(ph, 0, 'f', 2);
    info += QStringLiteral("NOTES   %1  (%2)\n").arg(m_notes.size()).arg(m_diff == QStringLiteral("hard") ? QStringLiteral("HARD") : QStringLiteral("STANDARD"));
    info += QStringLiteral("TOOL    %1\n").arg(m_toolType.toUpper());
    info += QStringLiteral("SNAP    1/%1 BEAT\n").arg(m_snapDiv);
    info += QStringLiteral("ZOOM    %1 px/s%2").arg(qRound(m_pxPerSec)).arg(m_dirty ? QStringLiteral("   *UNSAVED") : QString());
    m_info->setText(info);

    if (m_selInfo) {
        if (m_selected >= 0 && m_selected < m_notes.size()) {
            const ChartNote &n = m_notes[m_selected];
            QString s = QStringLiteral("选中音符 #%1\n").arg(m_selected);
            s += QStringLiteral("%1\n").arg(typeLabel(n.type));
            s += QStringLiteral("时间  %1 s\n轨道  L%2").arg(n.t, 0, 'f', 3).arg(n.lane + 1);
            if (n.type == QStringLiteral("hold"))
                s += QStringLiteral("\n时长  %1 s (%2 拍)").arg(n.dur, 0, 'f', 3).arg(n.dur / beat, 0, 'f', 2);
            m_selInfo->setText(s);
        } else {
            m_selInfo->setText(QStringLiteral("选中音符\n—\n\n当前工具：%1\n双击时间轴空白处落键").arg(typeLabel(m_toolType)));
        }
    }
    if (m_playBtn && !m_playing) m_playBtn->setText(QStringLiteral("PLAY // 播放 [SPACE]"));
}

void ChartEditorPage::saveChart()
{
    if (m_song.chartPath.isEmpty() && m_song.dir.isEmpty()) {
        toast(QStringLiteral("没有可保存的曲目"), true);
        return;
    }
    // 排序并重编 id（写盘顺序 = 时间优先、轨道次之）
    std::stable_sort(m_notes.begin(), m_notes.end(), [](const ChartNote &a, const ChartNote &b) {
        if (std::abs(a.t - b.t) > 1e-9) return a.t < b.t;
        return a.lane < b.lane;
    });
    m_selected = -1;

    QString outId = m_song.id;
    QString outDir = m_song.dir;
    QString outTitle = m_song.title;
    QString outSubtitle = m_song.subtitle;
    QString outArtist = m_song.artist;
    QString outChartPath;
    bool makeCopy = m_song.builtin || outDir.isEmpty();

    // 读取原始 JSON 作为模板（保留 notes/notesStandard 另一档、sections、lineKeys、meta 等字段）
    QJsonObject root;
    {
        QFile src(m_song.chartPath);
        if (src.open(QIODevice::ReadOnly)) root = QJsonDocument::fromJson(src.readAll()).object();
    }

    if (makeCopy) {
        outId = m_song.builtin ? (m_song.id + QStringLiteral("_edit")) : (m_song.id + QStringLiteral("_edit"));
        outDir = QDir(SongCatalog::songsDir()).filePath(outId);
        QDir().mkpath(outDir);
        outChartPath = QDir(outDir).filePath(QStringLiteral("chart.json"));
        outTitle = m_song.title + QStringLiteral(" [EDIT]");
        outSubtitle = m_song.subtitle;
        outArtist = QStringLiteral("写谱编辑副本");
        // 副本的 song.json：poster 复制进目录，mv 指向原曲媒体（避免复制 30 MB 视频）
        if (!m_song.posterPath.isEmpty() && QFileInfo::exists(m_song.posterPath)) {
            const QString dstPoster = QDir(outDir).filePath(QStringLiteral("poster") + QFileInfo(m_song.posterPath).suffix().prepend(QLatin1Char('.')));
            if (!QFileInfo::exists(dstPoster)) QFile::copy(m_song.posterPath, dstPoster);
        }
    } else {
        outChartPath = m_song.chartPath;
        const QString bak = QDir(outDir).filePath(QStringLiteral("chart.bak.json"));
        if (!QFileInfo::exists(bak) && QFileInfo::exists(outChartPath)) QFile::copy(outChartPath, bak);
    }

    // 更新谱面字段
    root.insert(QStringLiteral("title"), m_chart.title.isEmpty() ? outTitle : m_chart.title);
    root.insert(QStringLiteral("subtitle"), m_chart.subtitle.isEmpty() ? outSubtitle : m_chart.subtitle);
    root.insert(QStringLiteral("bpm"), m_chart.bpm);
    root.insert(QStringLiteral("duration"), m_chart.duration);
    root.insert(QStringLiteral("phase"), m_chart.phase);
    root.insert(QStringLiteral("beat"), 60.0 / qMax(1.0, m_chart.bpm));
    root.insert(QStringLiteral("bar"), (60.0 / qMax(1.0, m_chart.bpm)) * 4.0);
    QJsonArray arr;
    for (int i = 0; i < m_notes.size(); ++i) {
        const ChartNote &n = m_notes[i];
        QJsonObject o;
        o.insert(QStringLiteral("t"), std::round(n.t * 10000.0) / 10000.0);
        o.insert(QStringLiteral("lane"), std::clamp(n.lane, 0, 3));
        o.insert(QStringLiteral("type"), n.type);
        o.insert(QStringLiteral("dur"), n.type == QStringLiteral("hold") ? std::round(std::max(0.05, n.dur) * 10000.0) / 10000.0 : 0.0);
        o.insert(QStringLiteral("id"), i);
        arr.append(o);
    }
    root.insert(m_diff == QStringLiteral("hard") ? QStringLiteral("notes") : QStringLiteral("notesStandard"), arr);

    QFile out(outChartPath);
    if (!out.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
        toast(QStringLiteral("保存失败：无法写入 ") + outChartPath, true);
        return;
    }
    out.write(QJsonDocument(root).toJson(QJsonDocument::Indented));
    out.close();

    // song.json（自定义曲更新元数据；新建副本写一份完整元数据）
    QJsonObject meta;
    {
        QFile mf(QDir(outDir).filePath(QStringLiteral("song.json")));
        if (mf.open(QIODevice::ReadOnly)) meta = QJsonDocument::fromJson(mf.readAll()).object();
    }
    if (makeCopy || meta.isEmpty()) {
        meta.insert(QStringLiteral("id"), outId);
        meta.insert(QStringLiteral("title"), outTitle);
        meta.insert(QStringLiteral("subtitle"), outSubtitle);
        meta.insert(QStringLiteral("artist"), outArtist);
        meta.insert(QStringLiteral("bpm"), m_chart.bpm);
        meta.insert(QStringLiteral("duration"), m_chart.duration);
        if (!m_song.posterPath.isEmpty() && QFileInfo::exists(m_song.posterPath)) {
            const QString copied = QDir(outDir).filePath(QStringLiteral("poster") + QFileInfo(m_song.posterPath).suffix().prepend(QLatin1Char('.')));
            if (QFileInfo::exists(copied)) meta.insert(QStringLiteral("poster"), QFileInfo(copied).fileName());
        }
        if (!m_song.mvPath.isEmpty() && QFileInfo::exists(m_song.mvPath))
            meta.insert(QStringLiteral("mv"), QDir::fromNativeSeparators(m_song.mvPath));
        QFile mf(QDir(outDir).filePath(QStringLiteral("song.json")));
        if (mf.open(QIODevice::WriteOnly | QIODevice::Truncate))
            mf.write(QJsonDocument(meta).toJson(QJsonDocument::Indented));
    } else {
        meta.insert(QStringLiteral("bpm"), m_chart.bpm);
        meta.insert(QStringLiteral("duration"), m_chart.duration);
        QFile mf(QDir(outDir).filePath(QStringLiteral("song.json")));
        if (mf.open(QIODevice::WriteOnly | QIODevice::Truncate))
            mf.write(QJsonDocument(meta).toJson(QJsonDocument::Indented));
    }

    m_dirty = false;
    // 更新内存里的当前曲目信息（副本：之后继续编辑写回副本目录）
    m_song.id = outId;
    m_song.dir = outDir;
    m_song.chartPath = outChartPath;
    m_song.builtin = false;
    m_song.title = outTitle;
    m_song.artist = outArtist;
    m_song.standardCount = (m_diff == QStringLiteral("standard")) ? m_notes.size() : m_song.standardCount;
    m_song.hardCount = (m_diff == QStringLiteral("hard")) ? m_notes.size() : m_song.hardCount;

    toast(QStringLiteral("已保存：%1 键 → %2").arg(m_notes.size()).arg(QDir::toNativeSeparators(outChartPath)));
    qInfo().noquote() << "[editor] saved" << outId << m_diff << "notes=" << m_notes.size() << outChartPath;
    refreshInfo();
    emit saved(outId);
}

void ChartEditorPage::keyPressEvent(QKeyEvent *e)
{
    const Qt::KeyboardModifiers mods = e->modifiers();
    const bool ctrl = mods & Qt::ControlModifier;
    const double step = stepSec();
    const double beat = beatSec();
    auto nudge = [&](double dt, int dl) {
        if (m_selected < 0 || m_selected >= m_notes.size()) return;
        pushUndo();
        ChartNote &n = m_notes[m_selected];
        n.t = std::max(0.0, n.t + dt);
        n.lane = std::clamp(n.lane + dl, 0, 3);
        refreshInfo();
        if (m_timeline) m_timeline->update();
        if (m_preview) m_preview->update();
    };
    switch (e->key()) {
    case Qt::Key_Space:
        togglePlay();
        return;
    case Qt::Key_Escape:
        if (m_selected >= 0) {
            m_selected = -1;
            refreshInfo();
            if (m_timeline) m_timeline->update();
        } else {
            emit backRequested();
        }
        return;
    case Qt::Key_Delete:
    case Qt::Key_Backspace:
        deleteSelected();
        return;
    case Qt::Key_Z:
        if (ctrl) { undo(); return; }
        break;
    case Qt::Key_Y:
        if (ctrl) { redo(); return; }
        break;
    case Qt::Key_S:
        if (ctrl) { saveChart(); return; }
        break;
    case Qt::Key_C:
        if (ctrl && m_selected >= 0 && m_selected < m_notes.size()) {
            m_clip = m_notes[m_selected];
            m_hasClip = true;
            toast(QStringLiteral("已复制音符（%1）").arg(typeLabel(m_clip.type)));
            return;
        }
        break;
    case Qt::Key_V:
        if (ctrl && m_hasClip) {
            pushUndo();
            ChartNote n = m_clip;
            n.t = snapTime(m_time);
            m_notes.append(n);
            m_selected = m_notes.size() - 1;
            refreshInfo();
            if (m_timeline) m_timeline->update();
            if (m_preview) m_preview->update();
            return;
        }
        break;
    case Qt::Key_Left:
        nudge(-(mods & Qt::ShiftModifier ? beat : step), 0);
        return;
    case Qt::Key_Right:
        nudge(mods & Qt::ShiftModifier ? beat : step, 0);
        return;
    case Qt::Key_Up:
        nudge(0, -1);
        return;
    case Qt::Key_Down:
        nudge(0, 1);
        return;
    case Qt::Key_Home:
        stopPlayback();
        setTime(0.0);
        m_viewStart = 0.0;
        if (m_timeline) m_timeline->update();
        return;
    default:
        break;
    }
    QWidget::keyPressEvent(e);
}