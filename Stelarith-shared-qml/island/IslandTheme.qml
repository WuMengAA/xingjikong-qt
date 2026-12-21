import QtQuick 2.15

// 状态栏主题令牌（被控端岛专用）
//
// ⚠️ 本组件**不是 singleton**：本岛需要「深/浅两套」在运行期切换（跟随系统主题），
//    单例只能持有一份值。IslandRoot 里 new 两个实例（thLight / thDark）按需选。
//    （管理端 Theme.qml 也是同一做法；纯 pragma Singleton 无法深浅并存。）
//
// 色值来源：src/island.cpp 逐字照抄，改这里 = 改外观，务必与 C++ 版对比过再改。
//   · 严重度（island.cpp 556-558）
//   · 空闲态（island.cpp 644-689）：浅底 rgba(250,250,250,150) / 深底 rgba(20,20,20,140)
//   · 活动态（island.cpp 695-806）：fg/sub 两套
QtObject {
    id: themeRoot

    // ── 深浅模式 ─────────────────────────────────────────────
    property bool light: false

    // ── 两档不透明度（2026-11-04 ⑦「降低状态栏透明度和图标文字透明度」）──
    //   真值在 C++ IslandLayoutModel（QSettings island/surfaceAlpha|contentAlpha），
    //   经 context property islandLayout 注入岛引擎与设置页引擎；管理端同源
    //   IslandRoot 没有该实例 ⇒ typeof 守卫回落 1.0，改造前逐字观感（零回归）。
    //   两个分数分别乘到「底色类」与「前景类」令牌的 alpha 通道：本文件是岛颜色
    //   单一真源，17 个 fg / 20 个 sub / 14 个 accent 消费方自动跟随。
    //   ⚠️ 严重度/全屏通知 severity* 三色刻意不跟随：那是要压住桌面的安全类强提醒。
    readonly property real _sA: (typeof islandLayout !== "undefined" && islandLayout)
                                ? Math.max(0.55, islandLayout.surfaceAlpha / 100) : 1.0
                                // ↑ 0.55 = 底色可读底线（C++ reload/set 同步夹 55）；旧 30% 会糊进桌面
    readonly property real _cA: (typeof islandLayout !== "undefined" && islandLayout)
                                ? islandLayout.contentAlpha / 100 : 1.0

    // ── 空闲半胶囊（island.cpp 644-689）─────────────────────
    // ⚠️ 用显式 Qt.rgba 分量而不是读 color.a：QML 2.15 的 color 值类型不保证暴露
    //    .r/.g/.b/.a，按分量写可在被控端 2.15 与 Qt 6 两侧逐字一致。
    //    _sA/_cA = 1.0 时下式与改造前的 hex/rgba 数值完全相同（零回归，已核对）。
    property color idleBg:    light ? Qt.rgba(250/255, 250/255, 250/255, (150/255) * _sA)
                                    : Qt.rgba( 20/255,  20/255,  20/255, (140/255) * _sA)
    // 自绘时前景直接用 fg；空闲态 C++ 用 cf 颜色 = 与活动态一致
    property color idleFg:    light ? Qt.rgba( 22/255,  22/255,  22/255, _cA)
                                    : Qt.rgba(250/255, 250/255, 250/255, _cA)

    // ── 活动态（island.cpp 695-806）─────────────────────────
    property color bg:        light ? Qt.rgba(245/255, 245/255, 245/255, _sA)
                                    : Qt.rgba( 30/255,  30/255,  30/255, _sA)
    property color fg:        light ? Qt.rgba( 22/255,  22/255,  22/255, _cA)
                                    : Qt.rgba(250/255, 250/255, 250/255, _cA)
    property color sub:       light ? Qt.rgba(110/255, 110/255, 110/255, _cA)
                                    : Qt.rgba(200/255, 200/255, 200/255, _cA)
    // 边界（如实登记）：IslandRoot.qml:847 的 strokeColor 仍是 1px 硬编码描边，
    //   不跟随 _sA —— 它是零余量枢纽（3220/3220），本批刻意不碰；且 idle 态
    //   strokeWidth=0 根本不描边。仅活动态那根发丝线保留原观感，影响可忽略。

    // ── 2026-11-04 补三个「被消费但从未定义」的令牌（真 bug）──────
    //   用户报「组件里面的内容字看不清，还有白底白字」。
    //   IslandIdleSlot / IslandTileGrid / IslandTimetableFace 一直在读
    //   th.surfaceVariant / th.textPrimary / th.onAccent，而本文件从未定义过 ⇒
    //   读到的永远是 undefined ⇒ 三处全部落到各自硬编码兜底（#EEEEEE / #222222 /
    //   #2A2A2A），**深浅主题完全不跟随**：浅色模式下槽底仍是深灰、文字却是
    //   light 的深色 fg ⇒ 深压深看不清；平铺面签 #EEEEEE 亮底在深色岛上像贴白纸。
    //   定义于此＝单一真源，消费方自动跟随，不再各写各的兜底。
    property color surfaceVariant: light ? Qt.rgba(220/255, 220/255, 224/255, _sA)  // 药丸/面签/chip 底
                                        : Qt.rgba( 42/255,  42/255,  42/255, _sA)
    property color textPrimary:    light ? Qt.rgba( 22/255,  22/255,  22/255, _cA)  // 主文字（= fg，语义名）
                                        : Qt.rgba(250/255, 250/255, 250/255, _cA)
    property color onAccent:       light ? Qt.rgba(255/255, 255/255, 255/255, _cA)  // 压强调色底上的文字
                                        : Qt.rgba( 27/255,  27/255,  27/255, _cA)

    // ── 严重度（island.cpp 556-558，逐字）──
    // urgent = #B3261E（2026-10-13 取自当时的 MD3 error 色值，仅作取色来源沿用；
    // MD3 体系已于 2026-10-29/31 退役，本文件是岛自有令牌，不是 MD3）。
    // inform（琥珀）/ remind（绿）为协议语义档，保留原值。
    property color severityUrgent: Qt.rgba(179/255, 38/255, 30/255, 210/255)
    property color severityInform: Qt.rgba(200/255, 140/255, 10/255, 205/255)
    property color severityRemind: Qt.rgba(20/255, 140/255, 60/255, 205/255)
    property color severityNone:   "transparent"

    // ── 品牌强调色（进度条 / 下载态等，#198 文件传输进度用）──
    // accent = #6750A4（浅）/ #D0BCFF（深）：2026-10-13 由系统蓝改入时的取色来源，
    // 色值沿用至今；MD3 体系已退役，这里只是岛自己的强调色。island.cpp 无 accent（只 QML 侧用）。
    property color accent:    light ? Qt.rgba(103/255,  80/255, 164/255, _cA)
                                    : Qt.rgba(208/255, 188/255, 255/255, _cA)

    function severityColor(s) {
        if (s === "urgent") return severityUrgent
        if (s === "inform") return severityInform
        if (s === "remind") return severityRemind
        return severityNone
    }

    // 通知统一语义层（标签/图标/强调色/浅底/反差）在 IslandNoticeSpec.qml 单一维护。
    // ⚠️ IslandTheme 根是 QtObject（没有 default property），子对象必须作为属性值，
    //    不能直接嵌套；否则 QML 加载报 “Cannot assign to non-existent default property”，
    //    整座灵动岛在启动时静默消失（2026-12-21 实机日志复现）。
    readonly property var notice: IslandNoticeSpec { theme: themeRoot }

    // ── 通知视觉基线（2026-12-05 立）：描边/发光/强度只认这几条，页面里不写魔法数 ──
    property real notifyEdgeW:   1.5   // 卡片描边基线粗细
    property real notifyGlowW:   6     // 外发光粗边基线（接真模糊前的下限）
    property real notifyGlowMax: 22    // 外发光外扩上限
    // 强度只由档位派生（flash/breathe/slide → 1.0/0.75/0.45），是"越严重越张扬"的唯一曲线
    function notifyStrength(kind) {
        if (kind === "flash") return 1.0
        if (kind === "breathe") return 0.75
        return 0.45
    }

    // ── 字号（项目 UI 规范：12 注 / 13 正 / 14 徽标 / 16 标题）──
    property int fsNote:    12   // 描述小字
    property int fsBody:    13   // 正文字号（空闲时钟 13px Medium，对齐 island.cpp）
    property int fsBadge:   14   // 徽标 / 展开列表标题
    property int fsTitle:   15   // 收起态标题（island.cpp 15px bold）/ 17 展开态
    // 展开态标题自适应档位（15 → 64px，按字数收敛，见 IslandRoot 的 fitTitlePx）
    property int fsTitleXs:  15   // 长标题（≥33 字）
    property int fsTitleSm:  18   // 28–32 字
    property int fsTitleMd:  24   // 17–27 字
    property int fsTitleLg:  36   // 9–16 字
    property int fsTitleXl:  48   // 5–8 字
    property int fsTitleXxl: 64   // 1–4 字（最大，短通知/大数字）
    // 展开态描述的"大字档"（# 标题行用），比正文大一号
    property int fsBodyLg:   15

    // ── 形态（island.h Shape/Form 对齐）─────────────────────
    // ⚠️⚠️ 三档高度是**复刻值**，真源在 `control-qt/src/island.h::enum Shape`
    //     （`{ Idle = 44, Collapsed = 56, Expanded = 320 }`）—— 被控端尺寸由
    //     C++ `IslandOverlay::geometryForContent/geometryForForm` 定，QML 只拿它们当布局预算。
    //     2026-10-16（U 系列 D 档）修正历史漂移：idle 曾是 36、expanded 曾是 168
    //     （管理端旧 DynamicIsland 时代的残留值），与 C++ 分叉；其中 `shapeExpanded`
    //     当时全仓零消费，属死令牌。两端同值由 `scripts/test-island-metrics.mjs` 机器盯。
    //     `shapeIdle` 另有 4:3 约束：`shapeIdle * 3 === kIdleW(132)`（见 IslandRoot.implicitWidth）。
    property int shapeIdle:      44
    property int shapeCollapsed: 56
    property int shapeExpanded:  320

    // ── 间距（2026-10-27 · 统一布局规范：统一 spacing 阶梯）──────────
    // ⚠️ 新增但**不改既有行为**：各 face 之前硬编码的 4/8/12/16/20 现统一引这里，
    //   调用方若不引这些令牌、继续用裸数字，渲染结果与改造前完全一致。
    property real spXS: 4
    property real spS:  8
    property real spM:  12
    property real spL:  16
    property real spXL: 20

    // ── 圆角（2026-10-27 · 统一布局规范：对齐 IslandSurface 当前取值）────
    //   各 face 之前散落的 10/8/6 现统一引用，杜绝"同语义不同半径"。
    property real rCard:    10   // 独立容器（历史面板 / 卡片）
    property real rRow:     8    // 列表行
    property real rSection: 6    // 分组标签
    property real rPill:    999  // 胶囊 / 按钮 / chip

    // ── 列表 / 头部度量（2026-10-27 · 取代各面硬编码 48/32/18）─────────
    property real rowH:     48   // 列表单行高（标题+描述两行）
    property real headH:    32   // 面头部高
    property real sectionH: 18   // 分组标签高

    // ── 动效（2026-10-18 · 用户指令「统一动画时长为主题令牌」）──────────────
    // 之前只有 durShape/durFade 两个令牌，岛内另有 14 处**硬编码时长**
    // （60/75/80/90/120×6/160×2/180/200×2/600×2/1600×2）——
    // 改节奏要满岛找数字，且同一语义在不同文件里取不同值（120 出现在进度条、
    // 颜色过渡、宽高过渡三处，语义其实不同）。
    //
    // 现在按**三档动效阶梯**（2026-10-27 统一布局规范；阶梯划分最初参考已退役的
    //   docs/MD3风格与排版标准-2026-10-18.md §1.6，现以本文件为真源）建令牌：
    //   short 系列＝微交互（状态层/按键反馈/小位移）
    //   mid   系列＝常规过渡（颜色/进度/尺寸）
    //   long  系列＝大元素（几何形变/面板）
    // ⚠️ 旧名 durShape/durFade 保留为别名（存量零改动），语义映射见下。
    property int durInstant: 90    // 即时反馈（按下缩放等，短到"跟上手"）
    property int durXShort:  120   // 微过渡（进度条/颜色/小尺寸）
    property int durShort:   160   // 快速（透明度、悬停态）
    property int durMid:     200   // 常规（淡入淡出、状态切换）
    property int durLong:    380   // 几何形变（岛展开/收起，原 durShape）
    property int durXLong:   600   // 强调动作（弹幕滑入、大面板）

    // 旧名别名（迁移桥）—— 语义同 durLong / durMid
    property int durShape: durLong   // 几何缓动 380（管理端 DynamicIsland 同值）
    property int durFade:  durMid    // 淡入淡出 220 → 归到 mid 档 200

    // ── 统一过渡曲线（2026-11-18 · 数值对齐 Arc ArcMotion.Easings）───────
    //   过渡"流畅"的核心＝曲线。岛侧所有动效收敛到这一套平滑贝塞尔，
    //   替掉散落的 OutBack(overshoot≈1.7 会抖)/OutCubic/InOutSine/OutQuad。
    //   六值 bezierCurve 直接配 Easing.Bezier 用，逐值等于 Arc 组件 th.ease()
    //   （真源 D:/Stelarith/arc/ArcMotion.js Easings）——两端过渡语言数值一致。
    //   ⚠️ Arc 组件用自带 ArcTheme.ease()，不读本文件；统一的是"数值标准"，
    //      不是共享同一对象。改这里不会改 Arc，改 Arc 也不会改这里，需同步。
    readonly property var easeEnter:    [0.16, 1, 0.30, 1, 1, 1]  // 入场：快减速
    readonly property var easeStandard: [0.22, 1, 0.36, 1, 1, 1]  // 常规/主用：平滑减速
    readonly property var easeInOut:    [0.65, 0, 0.35, 1, 1, 1]  // 呼吸/往返
    readonly property var easeExit:     [0.70, 0, 0.84, 0, 1, 1]  // 退场：平滑加速

    //   2026-11-18 统一口径：岛侧圆角档位**只有上面四个**（rCard/rRow/rSection/rPill），
    //   各 face 一律引用它们，不再新增第三档或写死 12/13 等散值（见 §9.2 零硬编码）。
    //   跨端圆角数值统一（岛 10/8/6 ↔ 全局 Theme ↔ Arc 18/26）涉及 Theme.qml 真源，
    //   该文件由他线占用，本轮不动，登记待裁决。
}
