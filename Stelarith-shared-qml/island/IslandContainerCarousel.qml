pragma ComponentBehavior: Bound

import QtQuick

// 状态栏 · 轮播容器（2026-11-07 · ClassIsland carousel）
//
// 从 IslandContainerView.qml 拆出：四型里只有它需要"当前项 + 定时器 + 页码点"，
// 放一起会让主文件越过 200 行红线。
//
// ── 两个不能省的行为 ───────────────────────────────────────────
//   1. 页码点：不加就没人知道被轮播藏了什么。三节课倒计时只显示一节课，
//      老师会以为"没配好"。
//   2. 单子项/间隔 0/不可见时不跑定时器：教室机常年不关机，空转的定时器
//      每小时醒 450 次纯烧电（1024 老机器上肉眼可见的抖动）。
//
// ── 为什么点右半区而不是加按钮 ─────────────────────────────────
//   岛是触摸面，横向空间按内容算得很紧（island_bar_geometry.h 夹 [680,1100]）。
//   加两个箭头按钮等于给容器固定吃掉 60px，而滑一下的本能就是手势。
Item {
    id: root

    property var node: null
    property var childrenNodes: []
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

    readonly property int cur: (root.childrenNodes.length > 0)
                                 ? Math.min(root.childrenNodes.length - 1, tick.cur) : -1
    /** 自动间隔（ms）。缺省 8000；0 = 不自动。 */
    readonly property int intervalMs: {
        var v = node && node.props ? node.props.intervalMs : undefined
        return (v === undefined || v === null) ? 8000 : v
    }

    clip: true

    // ── 尺寸策略（2026-11-07 血泪）────────────────────────────────
    // 轮播**不靠子项撑尺寸**。子项（Host）的尺寸是它自己 Timer 里算的，要等 polish；
    // 在这之前读 item.height/childrenRect 全是 0，于是「根 0 → Loader 0 → item 0」
    // 三段互相等，**一像素都不画**（实测 carousel fg=0，stack 是 384）。
    // 宽度由上层行给定（真实 IslandRoot 里行宽确定），内层 Loader 用 width: parent.width；
    // 高度这里给一个下限：一行组件最小 24px，页码点再占 8px。
    readonly property int dotRowH: root.childrenNodes.length > 1 ? 8 : 0
    implicitWidth: 0
    implicitHeight: 24 + dotRowH

    // ⚠️ 不写 onLoaded+=赋值：sourceComponent 是**同步**加载的，onLoaded 触发那一刻
    // childrenNodes 往往还是空（root.cur = -1），item.node 被设成 null 后再也不会重跑
    // ⇒ Host 里 Loader 的 source 恒为空，**组件整块空白**（2026-11-07 实测：
    // 容器 360x32 尺寸正常、内部 QQuickLoader 一个子项都没有）。
    // 改成 hostComp 里直接**绑定** root.cur，列表一变就自动跟上。
    Loader {
        id: current
        anchors.fill: parent
        sourceComponent: (root.childrenNodes.length > 0) ? hostComp : null
    }

    Component {
        id: hostComp
        IslandComponentHost {
            node: (root.cur >= 0) ? root.childrenNodes[root.cur] : null
            path: root.path.concat([root.cur])
            rowIndex: root.rowIndex
            th: root.th
            registry: root.registry
            bridge: root.bridge
            dashboard: root.dashboard
            mediaState: root.mediaState
            dateInfo: root.dateInfo
            countdownInfo: root.countdownInfo
            weatherInfo: root.weatherInfo
            automationRef: root.automationRef
        }
    }

    Row {
        visible: root.childrenNodes.length > 1
        anchors.bottom: parent.bottom
        anchors.horizontalCenter: parent.horizontalCenter
        spacing: 4
        Repeater {
            model: root.childrenNodes.length
            delegate: Rectangle {
                required property int index
                width: 4
                height: 4
                radius: 2
                color: index === root.cur
                       ? ((root.th && root.th.textPrimary) ? root.th.textPrimary : "#FAFAFA")
                       : ((root.th && root.th.sub) ? root.th.sub : "#71717A")
                opacity: index === root.cur ? 1.0 : 0.4
            }
        }
    }

    MouseArea {
        anchors.right: parent.right
        width: parent.width / 2
        height: parent.height
        enabled: root.childrenNodes.length > 1
        onClicked: tick.next()
    }

    Timer {
        id: tick
        property int cur: 0
        interval: Math.max(1000, root.intervalMs)
        running: root.visible && root.childrenNodes.length > 1 && root.intervalMs > 0
        repeat: true
        onTriggered: next()
        function next() {
            if (root.childrenNodes.length <= 1) return
            cur = (cur + 1) % root.childrenNodes.length
        }
        // 子项数量变了要归零，否则 cur 越界会显示空白
        onCurChanged: if (cur >= root.childrenNodes.length) cur = 0
    }
}
