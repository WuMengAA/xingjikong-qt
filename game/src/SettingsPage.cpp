#include "SettingsPage.h"

#include "GameData.h"
#include "UiStyle.h"

#include "ElaComboBox.h"
#include "ElaLineEdit.h"
#include "ElaPushButton.h"
#include "ElaSlider.h"
#include "ElaSpinBox.h"
#include "ElaToggleSwitch.h"

#include <QDesktopServices>
#include <QFontMetricsF>
#include <QPainter>
#include <QSignalBlocker>
#include <QUrl>
#include <algorithm>

namespace {

const double kSpeeds[4] = {0.75, 1.0, 1.25, 1.5};

struct SetLayout {
    QRectF left, right;
    QRectF row[2][4];
    QRectF linePanel;         // 底部：4 轨判定线独立位置
    QRectF lineCell[4];       // 每轨一格（D / F / J / K）
    QRectF resetBtn, dataBtn;
};

SetLayout computeSet(const QSize &sz)
{
    SetLayout L;
    const double W = std::max(960, sz.width());
    const double H = std::max(600, sz.height());
    const double top = 56.0, gap = 20.0, bottomArea = 62.0;
    const double pw = (W - 48.0 - gap) / 2.0;
    const double lineH = 92.0, lineGap = 14.0;
    const double panelsH = H - top - lineGap - lineH - 20.0 - bottomArea;
    L.left = QRectF(24.0, top, pw, panelsH);
    L.right = QRectF(L.left.right() + gap, top, pw, L.left.height());
    // 每栏 4 行：列 0 标签(0.38)，列 1 控件(0.46)
    const double bodyTop = 52.0;
    const double rowH = (L.left.height() - bodyTop - 12.0) / 4.0;
    for (int r = 0; r < 4; ++r) {
        const double y0 = L.left.y() + bodyTop + r * rowH;
        L.row[0][r] = QRectF(L.left.x(), y0, L.left.width(), rowH);
        L.row[1][r] = QRectF(L.right.x(), y0, L.right.width(), rowH);
    }
    L.linePanel = QRectF(24.0, top + panelsH + lineGap, W - 48.0, lineH);
    const double cellW = (L.linePanel.width() - 40.0) / 4.0;
    for (int i = 0; i < 4; ++i) {
        L.lineCell[i] = QRectF(L.linePanel.x() + 20.0 + i * cellW, L.linePanel.y() + 38.0, cellW, lineH - 44.0);
    }
    L.dataBtn = QRectF(W - 24 - 200, H - 20 - 40, 200, 40);
    L.resetBtn = QRectF(L.dataBtn.x() - 12 - 170, H - 20 - 40, 170, 40);
    return L;
}

QString fmtSpeed(double s)
{
    return QStringLiteral("%1x").arg(s, 0, 'f', 2);
}

} // namespace

SettingsPage::SettingsPage(const GameSettings &settings, QWidget *parent) : QWidget(parent)
{
    setObjectName(QStringLiteral("SettingsPage"));
    setFocusPolicy(Qt::StrongFocus);
    setMinimumSize(960, 600);
    m_settings = settings;

    m_nameEdit = new ElaLineEdit(this);
    m_nameEdit->setMaxLength(16);
    m_nameEdit->setPlaceholderText(QStringLiteral("PLAYER"));
    m_nameEdit->setFixedHeight(36);

    m_volumeSlider = new ElaSlider(Qt::Horizontal, this);
    m_volumeSlider->setRange(0, 100);
    m_volumeSlider->setSingleStep(1);
    m_volumeSlider->setPageStep(10);
    m_volumeSlider->setFixedHeight(32);

    m_diffBox = new ElaComboBox(this);
    m_diffBox->addItem(QStringLiteral("STANDARD  //  标准"));
    m_diffBox->addItem(QStringLiteral("HARD  //  困难"));
    m_diffBox->setFixedHeight(36);

    m_autoSwitch = new ElaToggleSwitch(this);

    m_speedBox = new ElaComboBox(this);
    m_speedBox->addItem(QStringLiteral("0.75x  //  慢速熟悉"));
    m_speedBox->addItem(QStringLiteral("1.00x  //  标准"));
    m_speedBox->addItem(QStringLiteral("1.25x  //  高速"));
    m_speedBox->addItem(QStringLiteral("1.50x  //  极限"));
    m_speedBox->setFixedHeight(36);

    m_offsetBox = new ElaSpinBox(this);
    m_offsetBox->setRange(-300, 300);
    m_offsetBox->setSingleStep(5);
    m_offsetBox->setSuffix(QStringLiteral(" ms"));
    m_offsetBox->setFixedHeight(36);

    for (int i = 0; i < 4; ++i) {
        m_laneX[i] = new ElaSpinBox(this);
        m_laneX[i]->setRange(-260, 260);
        m_laneX[i]->setSingleStep(4);
        m_laneX[i]->setFixedHeight(32);
        m_laneY[i] = new ElaSpinBox(this);
        m_laneY[i]->setRange(-260, 260);
        m_laneY[i]->setSingleStep(4);
        m_laneY[i]->setFixedHeight(32);
        connect(m_laneX[i], QOverload<int>::of(&QSpinBox::valueChanged), this, [this](int) { emitChanged(); });
        connect(m_laneY[i], QOverload<int>::of(&QSpinBox::valueChanged), this, [this](int) { emitChanged(); });
    }

    m_mvSwitch = new ElaToggleSwitch(this);
    m_syncSwitch = new ElaToggleSwitch(this);

    m_resetBtn = new ElaPushButton(QStringLiteral("RESET  //  恢复默认"), this);
    m_resetBtn->setIsAccent(false);
    m_resetBtn->setLightDefaultColor(QColor(255, 255, 252));
    m_resetBtn->setLightHoverColor(QColor(235, 238, 228));
    m_resetBtn->setLightPressColor(QColor(215, 220, 208));
    m_resetBtn->setLightTextColor(Ui::kInk);

    m_dataBtn = new ElaPushButton(QStringLiteral("OPEN DATA  //  打开数据目录"), this);
    m_dataBtn->setIsAccent(false);
    m_dataBtn->setLightDefaultColor(Ui::kInk);
    m_dataBtn->setLightHoverColor(QColor(38, 46, 42));
    m_dataBtn->setLightPressColor(QColor(0, 0, 0));
    m_dataBtn->setLightTextColor(QColor(240, 244, 238));

    connect(m_nameEdit, &QLineEdit::textEdited, this, [this](const QString &) { emitChanged(); });
    connect(m_volumeSlider, &QSlider::valueChanged, this, [this](int) { emitChanged(); });
    connect(m_diffBox, QOverload<int>::of(&QComboBox::currentIndexChanged), this, [this](int) { emitChanged(); });
    connect(m_autoSwitch, &ElaToggleSwitch::toggled, this, [this](bool) { emitChanged(); });
    connect(m_speedBox, QOverload<int>::of(&QComboBox::currentIndexChanged), this, [this](int) { emitChanged(); });
    connect(m_offsetBox, QOverload<int>::of(&QSpinBox::valueChanged), this, [this](int) { emitChanged(); });
    connect(m_mvSwitch, &ElaToggleSwitch::toggled, this, [this](bool) { emitChanged(); });
    connect(m_syncSwitch, &ElaToggleSwitch::toggled, this, [this](bool) { emitChanged(); });
    connect(m_resetBtn, &QPushButton::clicked, this, [this] {
        GameSettings d;
        d.playerName = cleanPlayerName(d.playerName);
        applySettings(d);
        emit settingsChanged(currentSettings());
    });
    connect(m_dataBtn, &QPushButton::clicked, this, [this] {
        QDesktopServices::openUrl(QUrl::fromLocalFile(GameData::dir()));
    });

    applySettings(settings);
}

void SettingsPage::applySettings(const GameSettings &s)
{
    m_settings = s;
    const QSignalBlocker b1(m_nameEdit), b2(m_volumeSlider), b3(m_diffBox), b4(m_autoSwitch),
        b5(m_speedBox), b6(m_offsetBox), b7(m_mvSwitch), b8(m_syncSwitch);
    m_nameEdit->setText(cleanPlayerName(s.playerName));
    m_volumeSlider->setValue(qBound(0, s.volume, 100));
    m_diffBox->setCurrentIndex(s.diff == QStringLiteral("hard") ? 1 : 0);
    m_autoSwitch->setIsToggled(s.autoPlay);
    int speedIdx = 1;
    double best = 1e9;
    for (int i = 0; i < 4; ++i) {
        const double d = std::abs(kSpeeds[i] - s.speed);
        if (d < best) { best = d; speedIdx = i; }
    }
    m_speedBox->setCurrentIndex(speedIdx);
    m_offsetBox->setValue(qBound(-300, s.offsetMs, 300));
    m_mvSwitch->setIsToggled(s.mv);
    m_syncSwitch->setIsToggled(s.syncEnabled);
    for (int i = 0; i < 4; ++i) {
        const QSignalBlocker bx(m_laneX[i]), by(m_laneY[i]);
        m_laneX[i]->setValue(qRound(qBound(-260.0, s.laneDx[i], 260.0)));
        m_laneY[i]->setValue(qRound(qBound(-260.0, s.laneDy[i], 260.0)));
    }
    update();
}

GameSettings SettingsPage::currentSettings() const
{
    GameSettings s = m_settings;
    s.playerName = cleanPlayerName(m_nameEdit->text());
    s.volume = qBound(0, m_volumeSlider->value(), 100);
    s.diff = m_diffBox->currentIndex() == 1 ? QStringLiteral("hard") : QStringLiteral("standard");
    s.autoPlay = m_autoSwitch->getIsToggled();
    s.speed = kSpeeds[std::clamp(m_speedBox->currentIndex(), 0, 3)];
    s.offsetMs = qBound(-300, m_offsetBox->value(), 300);
    s.mv = m_mvSwitch->getIsToggled();
    s.syncEnabled = m_syncSwitch->getIsToggled();
    for (int i = 0; i < 4; ++i) {
        s.laneDx[i] = qBound(-260, m_laneX[i]->value(), 260);
        s.laneDy[i] = qBound(-260, m_laneY[i]->value(), 260);
    }
    return s;
}

void SettingsPage::emitChanged()
{
    m_settings = currentSettings();
    update();
    emit settingsChanged(m_settings);
}

void SettingsPage::resizeEvent(QResizeEvent *event)
{
    QWidget::resizeEvent(event);
    const SetLayout L = computeSet(size());
    auto place = [&](int col, int r, QWidget *w, bool toggle = false, double toggleScale = 1.0) {
        const QRectF row = L.row[col][r];
        const double cx = row.x() + row.width() * 0.40;
        const double cw = row.width() * 0.46 * toggleScale;
        const int h = toggle ? 32 : 36;
        w->setGeometry(static_cast<int>(cx), static_cast<int>(row.center().y() - h / 2.0), static_cast<int>(cw), h);
    };
    place(0, 0, m_nameEdit);
    place(0, 1, m_volumeSlider, false, 0.80);
    place(0, 2, m_diffBox);
    place(0, 3, m_autoSwitch, true, 0.22);
    place(1, 0, m_speedBox);
    place(1, 1, m_offsetBox, false, 0.50);
    place(1, 2, m_mvSwitch, true, 0.22);
    place(1, 3, m_syncSwitch, true, 0.22);
    m_resetBtn->setGeometry(L.resetBtn.toRect());
    m_dataBtn->setGeometry(L.dataBtn.toRect());
    // 4 轨判定线位置：每格 [X spin][Y spin]
    for (int i = 0; i < 4; ++i) {
        const QRectF &c = L.lineCell[i];
        const double spinW = std::min(74.0, (c.width() - 66.0) / 2.0);
        const double cy = c.center().y() - 16.0;
        m_laneX[i]->setGeometry(static_cast<int>(c.x() + 58.0), static_cast<int>(cy), static_cast<int>(spinW), 32);
        m_laneY[i]->setGeometry(static_cast<int>(c.x() + 58.0 + spinW + 6.0), static_cast<int>(cy), static_cast<int>(spinW), 32);
    }
}

void SettingsPage::paintEvent(QPaintEvent *event)
{
    Q_UNUSED(event);
    QPainter p(this);
    p.setRenderHint(QPainter::Antialiasing, true);
    p.setRenderHint(QPainter::TextAntialiasing, true);
    const double W = width(), H = height();
    const SetLayout L = computeSet(size());

    Ui::paperBg(p, W, H);
    Ui::headerBar(p, W, QStringLiteral("SETTINGS // 设置"), QStringLiteral("AUTO-SAVE  ·  PLAYER %1").arg(cleanPlayerName(m_settings.playerName)));

    const QString titles[2] = {QStringLiteral("PLAYER & AUDIO // 玩家与声音"), QStringLiteral("GAMEPLAY // 演奏与同步")};
    const QRectF panels[2] = {L.left, L.right};
    for (int c = 0; c < 2; ++c) {
        const QRectF &pn = panels[c];
        p.setPen(QPen(Ui::kInk, 2.0));
        p.setBrush(Ui::kCard);
        p.drawPath(Ui::chamfer(pn.x(), pn.y(), pn.width(), pn.height(), 14));
        p.setPen(Qt::NoPen);
        p.setBrush(Ui::kInk);
        p.drawRect(QRectF(pn.x() + 2, pn.y() + 2, pn.width() - 4, 44));
        p.setBrush(Ui::kGold);
        p.drawRect(QRectF(pn.x() + 2, pn.y() + 2, 8, 44));
        Ui::txt(p, titles[c], pn.x() + 24, pn.y() + 30, 13.5, Ui::kGold, QStringLiteral("Consolas"), 700,
                Qt::AlignLeft | Qt::AlignBaseline, 0.5);
    }

    struct RowDef { QString idx; QString label; QString hint; };
    const RowDef leftRows[4] = {
        {QStringLiteral("01"), QStringLiteral("玩家名  PLAYER NAME"), QStringLiteral("排行榜显示名 · 最多 16 字")},
        {QStringLiteral("02"), QStringLiteral("音量  VOLUME"), QStringLiteral("游戏内音频输出音量")},
        {QStringLiteral("03"), QStringLiteral("默认难度  DIFFICULTY"), QStringLiteral("主界面与曲库默认进入的谱面")},
        {QStringLiteral("04"), QStringLiteral("自动演示  AUTOPLAY"), QStringLiteral("不计入排行榜 · 仅作观赏")},
    };
    const RowDef rightRows[4] = {
        {QStringLiteral("01"), QStringLiteral("音符速度  NOTE SPEED"), QStringLiteral("下落速度倍率")},
        {QStringLiteral("02"), QStringLiteral("延迟校准  OFFSET"), QStringLiteral("正数 = 判定整体后移")},
        {QStringLiteral("03"), QStringLiteral("MV 背景  VIDEO"), QStringLiteral("关闭后用程序化舞台")},
        {QStringLiteral("04"), QStringLiteral("同步星集控  SYNC"), QStringLiteral("成绩摘要经宿主通道推送")},
    };
    for (int c = 0; c < 2; ++c) {
        const QRectF &pn = panels[c];
        const RowDef *rows = c == 0 ? leftRows : rightRows;
        for (int r = 0; r < 4; ++r) {
            const QRectF &row = L.row[c][r];
            p.setPen(QPen(QColor(10, 13, 12, 26), 1.0));
            p.drawLine(QPointF(pn.x() + 20, row.top()), QPointF(pn.right() - 20, row.top()));
            const double ly = row.center().y();
            Ui::txt(p, rows[r].idx, pn.x() + 22, ly + 5, 11, QColor(10, 13, 12, 90), QStringLiteral("Consolas"), 700);
            Ui::txt(p, rows[r].label, pn.x() + 50, ly - 2, 13.5, Ui::kInk, QStringLiteral("Microsoft YaHei UI"), 800);
            Ui::txt(p, rows[r].hint, pn.x() + 50, ly + 16, 10, Ui::kDim, QStringLiteral("Microsoft YaHei UI"), 500);
        }
    }

    // 底部：4 轨独立判定线位置面板
    {
        const QRectF &pn = L.linePanel;
        p.setPen(QPen(Ui::kInk, 2.0));
        p.setBrush(Ui::kCard);
        p.drawPath(Ui::chamfer(pn.x(), pn.y(), pn.width(), pn.height(), 14));
        p.setPen(Qt::NoPen);
        p.setBrush(Ui::kInk);
        p.drawRect(QRectF(pn.x() + 2, pn.y() + 2, pn.width() - 4, 32));
        p.setBrush(Ui::kGold);
        p.drawRect(QRectF(pn.x() + 2, pn.y() + 2, 8, 32));
        Ui::txt(p, QStringLiteral("判定线位置  LANE JUDGEMENT LINE  //  4 轨独立 · X / Y（逻辑像素）"),
                pn.x() + 24, pn.y() + 23, 12.5, Ui::kGold, QStringLiteral("Microsoft YaHei UI"), 800,
                Qt::AlignLeft | Qt::AlignBaseline, 0.3);
        static const QString laneKeys[4] = {QStringLiteral("D 轨"), QStringLiteral("F 轨"),
                                            QStringLiteral("J 轨"), QStringLiteral("K 轨")};
        for (int i = 0; i < 4; ++i) {
            const QRectF &c = L.lineCell[i];
            if (i > 0) {
                p.setPen(QPen(QColor(10, 13, 12, 30), 1.0));
                p.drawLine(QPointF(c.x(), c.top() + 2), QPointF(c.x(), c.bottom() - 2));
            }
            Ui::txt(p, laneKeys[i], c.x() + 6, c.center().y() + 1, 13, Ui::kInk,
                    QStringLiteral("Microsoft YaHei UI"), 800);
            Ui::txt(p, QStringLiteral("X / Y"), c.x() + 6, c.center().y() + 16, 9, Ui::kDim,
                    QStringLiteral("Consolas"), 600);
        }
    }

    // 状态读数（开关旁 / 滑条右）
    auto stateAt = [&](const QRectF &row, bool on, const QString &onText, const QString &offText) {
        Ui::txt(p, on ? onText : offText, row.x() + row.width() * 0.40 + 74, row.center().y() + 4.5, 12,
                on ? Ui::kInk : Ui::kDim, QStringLiteral("Microsoft YaHei UI"), 600);
    };
    stateAt(L.row[0][3], m_autoSwitch->getIsToggled(), QStringLiteral("ON  //  自动演示"), QStringLiteral("OFF //  手动游玩"));
    stateAt(L.row[1][2], m_mvSwitch->getIsToggled(), QStringLiteral("ON  //  MV 联动"), QStringLiteral("OFF //  纯程序化舞台"));
    stateAt(L.row[1][3], m_syncSwitch->getIsToggled(), QStringLiteral("ON  //  入队并推送"), QStringLiteral("OFF //  仅本机保存"));

    // 音量读数
    {
        const QRectF &row = L.row[0][1];
        const int v = m_volumeSlider->value();
        const double rx = row.x() + row.width() * 0.40 + row.width() * 0.46 * 0.80 + 14;
        Ui::txt(p, QString::number(v), rx, row.center().y() + 6, 22, Ui::kInk, QStringLiteral("Bahnschrift"), 900);
        Ui::txt(p, QStringLiteral("/ 100"), rx + 44, row.center().y() + 5, 10.5, Ui::kDim, QStringLiteral("Consolas"), 500);
    }

    // 底部说明
    Ui::txt(p, QStringLiteral("// 设置即时生效并写入 QSettings；曲库 / 排行榜 / 同步队列存于数据目录"),
            24, H - 32, 10.5, Ui::kDim, QStringLiteral("Microsoft YaHei UI"), 500);
    Ui::txt(p, QStringLiteral("ENDFIELD RHYTHM v1.2.7"), W - 24, H - 10, 10, Ui::kDim, QStringLiteral("Consolas"), 500,
            Qt::AlignRight | Qt::AlignBaseline, 0.4);
}