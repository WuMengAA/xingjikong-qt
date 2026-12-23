pragma ComponentBehavior: Bound

import QtQuick

// 状态栏 · 容器视图（2026-11-07 · ClassIsland 四种容器）
//
// ── 四种容器是什么 ──────────────────────────────────────────────
//   stack    堆叠：子项横排紧挨着，主行默认就是这个（现在的岛就是这个形状）
//   carousel 轮播：同一位置只显示一个，自动切换 + 手动翻；子项多而宽度不够时用
//   scroll   滚动：子项排成一行，超出可横向拖动。桌面岛几乎不会超宽（C++ 按内容算宽度），
//            这条路径主要给竖屏/手机端复用 IslandRoot 时用 —— 实现单独在
//            IslandContainerScroll.qml（放这里会让本文件越过 200 行红线）
//   group    分组：带标题的分隔块，纯视觉分组，不改变子项排布
//
// ── 为什么容器必须可嵌套 ────────────────────────────────────────
//   2026-11-03 那版的「方向」是 IslandRoot 上的一个全局字段（carousel/tiled），
//   代价是全岛同一时刻只能选一种排布。CI 的容器是树里的节点，所以可以
//   「一个堆叠里放一个轮播，轮播的第一屏再是个分组」。本文件是那棵树的一层。
//
// ── 为什么自己写而不复用 IslandTileGrid ─────────────────────────
//   TileGrid 是"等分格子"语义（锁列数、固定格子尺寸）。容器要的是"按内容定尺寸再排"，
//   取值逻辑相反；混用会退化成"要么裁切、要么留大片空白"。
//
// ── 递归与深度 ─────────────────────────────────────────────────
//   本文件用 Loader 再拉 IslandComponentHost，Host 在子节点是容器时又拉回本文件。
//   不在 QML 侧二次防深度：C++ IslandBoard::fromJson 读入时已丢弃超深节点，
//   两处都防会让人以为有备份，实际改一处另一处悄悄兜住问题。
//
// ── 为什么不发明样式 ───────────────────────────────────────────
//   容器只负责"排"，不负责"长什么样"：颜色全取 th（IslandTheme），子组件自己画。
//   一旦容器开始画底色/边框，嵌套两层就是三层叠加的暗块 —— 2026-10-21 那类事故的来源。

Item {
    id: view

    // ── 入参（与 IslandComponentHost 同名同义，便于递归时直传）──────
    property var node: null
    property int rowIndex: 0
    property var path: []
    property var th: null
    property var registry: []
    property var bridge: null
    property var dashboard: null
    property var mediaState: null
    property var dateInfo: null
    property var countdownInfo: null
    property var weatherInfo: null
    property var automationRef: null

    /** 容器类型：stack | carousel | scroll | group。不认识按 stack（不丢整行）。 */
    readonly property string kind: (node && node.containerKind) ? node.containerKind : "stack"
    /** 子节点数组。空容器在 C++ 侧已被回收；这里空着只是防御 C++↔QML 竞态。 */
    // ⚠️ 必须 `.slice()` 成真正的 JS Array：`node.children` 从 QVariantList 过来是
    // V4ReferenceObject 数组，Repeater 拿它建模会**静默创建 0 个 delegate**（不报错）。
    // `.slice()` 之后是普通 Array，Repeater 正常。这是 2026-11-07 渲染探针抓到的第三个
    // "静默全空"根因（一：IslandClock 的 theme；二：required property modelData）。
    readonly property var childNodes: (node && node.children) ? node.children.slice() : []

    readonly property int gap: 8   // 与岛内既有 8/16 口径一致；用 4 会显得碎
    /** 通用组件模板 · 方向（2026-12-16）：h 横排 / v 竖排。缺省 h（老配置零变化）。 */
    readonly property string direction: (node && node.props && node.props.direction) ? node.props.direction : "h"

    // ⚠️ 2026-11-07 修：原先对 carousel / scroll 直接写死 `implicitWidth = 0`，
    // 而那两个文件本身也没声明任何尺寸 ⇒ 容器恒为 0 宽，**一像素都不画**
    //（四种容器各跑一遍渲染探针时，stack/group 有 384 个前景像素，carousel/scroll 是 0）。
    // 现在统一从各自的 Loader 取：加载出来什么尺寸就是什么尺寸。
    implicitWidth: {
        if (kind === "carousel") return carouselLoader.item ? carouselLoader.item.implicitWidth : 0
        if (kind === "scroll") return scrollLoader.item ? scrollLoader.item.implicitWidth : 0
        return rowFlow.implicitWidth
    }
    implicitHeight: {
        if (kind === "carousel") return carouselLoader.item ? carouselLoader.item.implicitHeight : 0
        if (kind === "scroll") return scrollLoader.item ? scrollLoader.item.implicitHeight : 0
        return rowFlow.implicitHeight
    }

    // ── stack / group：横排 ────────────────────────────────────
    // group 与 stack 排布完全相同，只多一个标题行。
    Column {
        id: rowFlow
        spacing: view.gap
        visible: view.kind === "stack" || view.kind === "group"

        Text {
            visible: view.kind === "group"
            text: (view.node && view.node.props && view.node.props.title) ? view.node.props.title : ""
            color: (view.th && view.th.textPrimary) ? view.th.textPrimary : "#71717A"
            font.pixelSize: 11
            font.bold: true
        }

        Grid {
            id: rowLayout
            spacing: view.gap
            flow: Grid.LeftToRight
            // h ⇒ 一行排开（列数 = 子项数）；v ⇒ 单列竖排
            columns: view.direction === "v" ? 1 : Math.max(1, view.childNodes.length)
            visible: view.kind === "stack" || view.kind === "group"
            Repeater {
                model: view.childNodes
                delegate: IslandComponentHost {
                    // ⚠️ 2026-11-07 渲染探针定案：`pragma ComponentBehavior: Bound` 下
                    // **`index` / `modelData` 不再隐式注入**，不显式 required 就会抛
                    // ReferenceError 并被 Qt 6 静默丢整个 delegate（不报错、不出 item）。
                    // 这条是与 clock 的 theme 契约并列的「静默全空」根因。
                    required property int index
                    required property var modelData
                    node: modelData
                    rowIndex: view.rowIndex
                    path: view.path.concat([index])
                    th: view.th
                    registry: view.registry
                    bridge: view.bridge
                    dashboard: view.dashboard
                    mediaState: view.mediaState
                    dateInfo: view.dateInfo
                    countdownInfo: view.countdownInfo
                    weatherInfo: view.weatherInfo
                    automationRef: view.automationRef
                }
            }
        }
    }

    // ── scroll：交给独立文件 ──────────────────────────────────
    Loader {
        id: scrollLoader
        // 滚动容器同理：宽度由上层行给定，内容超出靠 Flickable 拖。
        width: view.width > 0 ? view.width : 0
        height: item ? item.implicitHeight : 0
        active: view.kind === "scroll"
        source: active ? "IslandContainerScroll.qml" : ""
        onLoaded: {
            if (!item) return
            item.childrenNodes = view.childNodes
            item.rowIndex = view.rowIndex
            item.path = view.path
            item.th = view.th
            item.registry = view.registry
            item.bridge = view.bridge
            item.dashboard = view.dashboard
            item.mediaState = view.mediaState
            item.dateInfo = view.dateInfo
            item.countdownInfo = view.countdownInfo
            item.weatherInfo = view.weatherInfo
            item.automationRef = view.automationRef
        }
    }

    // ── carousel：单屏 + 定时切换（拆出 IslandContainerCarousel.qml 守 200 行）──
    Loader {
        id: carouselLoader
        // 轮播的真实语义是"占满父宽"：父宽由上层行给定（真实 IslandRoot 里行宽确定）。
        // 不能写成 item.implicitWidth —— 那会和 carousel 内部"尺寸取 item"互相等成 0。
        width: view.width > 0 ? view.width : 0
        height: item ? item.implicitHeight : 0
        active: view.kind === "carousel"
        source: active ? "IslandContainerCarousel.qml" : ""
        onLoaded: {
            if (!item) return
            item.node = view.node
            item.childrenNodes = view.childNodes
            item.rowIndex = view.rowIndex
            item.path = view.path
            item.th = view.th
            item.registry = view.registry
            item.bridge = view.bridge
            item.dashboard = view.dashboard
            item.mediaState = view.mediaState
            item.dateInfo = view.dateInfo
            item.countdownInfo = view.countdownInfo
            item.weatherInfo = view.weatherInfo
            item.automationRef = view.automationRef
        }
    }
}
