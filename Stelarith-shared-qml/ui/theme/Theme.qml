pragma Singleton

// 星集控 · 设计令牌唯一真源（Theme）—— 2026-10-29 QtShadcn 规范落地
//
// ── 定位 ────────────────────────────────────────────────────────────────
// 全项目**唯一**的主题令牌入口。页面/组件里只准写 `Theme.color.primary`、
// `Theme.radius.lg`、`Theme.spacing.md` 这类语义引用；**页面里出现任何 Hex 一律违规**。
// （令牌文件本身是调色板，字面量理应住在这里 —— 这是唯一定义处。）
//
// ── 为什么自带色值、不 import QtShadcn ──────────────────────────────────
// 原先实现是 `ThemeManager.tokens[...]` 的绑定，但 QtShadcn 在本工程是 **static QML 模块**
// （qmldir 写 `optional plugin QtShadcnplugin`、无 .dll、插件目标未编译），
// 导致任何**未链接 QtShadcn 的宿主**（探针、qml.exe、未来工具）加载 Theme 直接失败：
//   `module "QtShadcn" plugin "QtShadcnplugin" not found`
// ⇒ 改为自带调色板，解除运行时依赖。色值来源标注见各项注释，视觉与 shadcn 默认一致。
//
// ── 关于"页面底 vs 卡片底"为什么必须不同 ─────────────────────────────────
// 规范要求「禁边框、靠背景色差分区」。而 shadcn 默认 dark 里 background 与 card **同为
// #09090b** ⇒ 无边可依、也无声色差，卡片会"糊"在一起。故按规范本意取值：
//   浅色：页面 极浅灰 / 卡片 纯白      深色：页面 近黑 / 卡片 深灰
// 这样去掉边框后区域依然分得开。
//

import QtQuick

ThemeCore {

    // ═════════════════════════════════════════════════════════════════════
    // ---------------------------------------------------------------------
    // 背景：历史页面/组件里有大量 `th.xxx`（th = ctx.window.th）。原先 th 指向
    // 处置：不逐个改 70+ 处 border + 48 个键，而是**在令牌层一次性补齐别名**，
    //         · `th.stroke` 等自动失效（透明），无边框规范立刻全局生效；
    //         · 品牌紫 primary 不再泄漏到次要控件（映射到中性 accent）；
    //         · 页面代码零改动，不会改坏 900 行的业务布局。
    // 边界：这是**过渡兼容层**，新代码一律直接写 Theme.color.* / Theme.spacing.*，
    //       不要再用这些别名；每日新增页面若需要新别名，先评估能否直接用 Theme。
    // ═════════════════════════════════════════════════════════════════════

    readonly property color cBackground: color.background
    readonly property color cSurface: color.surface
    readonly property color cSurfaceVar: color.surfaceVariant
    readonly property color cOnSurface: color.textPrimary
    readonly property color cOnSurfaceVar: color.textSecondary
    readonly property color cPrimary: color.textPrimary
    readonly property color cOnPrimary: color.background
    readonly property color cSecondary: color.surfaceVariant
    readonly property color cSecondaryCont: color.surfaceVariant
    readonly property color cOnSecondaryCont: color.textPrimary
    readonly property color cContLow: color.surfaceVariant
    readonly property color cError: color.destructive
    readonly property color cOnError: color.destructiveForeground
    readonly property color cOutline: "transparent"
    readonly property color cOutlineVar: "transparent"
    readonly property color stroke: "transparent"
    readonly property color stroke2: "transparent"
    readonly property color line: "transparent"
    readonly property color sepline: color.surfaceVariant

    // ── 浅色语义（工具面板 / 悬浮层）──
    readonly property color canvas: color.background
    readonly property color card: color.surface
    readonly property color panel: color.surface
    readonly property color win: color.surface
    readonly property color hover: color.accent
    readonly property color hover2: color.surfaceVariant
    readonly property color inv: color.textPrimary
    readonly property color fg: color.textPrimary
    readonly property color fg3: color.textSecondary
    readonly property color fg4: color.textSecondary
    readonly property color ph: color.textSecondary
    readonly property color op: color.textSecondary
    readonly property color acc: color.textPrimary
    readonly property color ok: color.success
    readonly property color err: color.destructive
    readonly property color cream: color.surface

    // ── 排版别名 ──
    readonly property int headlineS: 24
    readonly property int titleM: 18
    readonly property int bodyM: 14
    readonly property int body: 14
    readonly property int labelL: 13

    // ── 圆角别名 ──
    readonly property int rXS: radius.sm
    readonly property int rL: radius.lg
    readonly property int rWin: radius.xl
    readonly property int rCard: radius.lg
    readonly property int rCtrl: radius.md
    /** 药丸：shadcn 不再用 +∞ 圆角，收敛到 lg（避免按钮变胶囊） */
    readonly property int rFull: radius.lg

    // ── 动效别名 ──
    readonly property int durShort: motion.fast
}
