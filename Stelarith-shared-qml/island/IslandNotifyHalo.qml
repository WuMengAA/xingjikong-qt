import QtQuick 2.15

// 灵动岛 · 通知描边与发光（2026-12-05 基线版）
//
// 只三件东西，不再按档位各堆一层边：
//   ① 卡内柔光  —— 极淡同色填充，负责"这张卡亮了一下"
//   ② 描边      —— 贴卡边的一条实边，粗细 ≥ 主题基线 notifyEdgeW
//   ③ 外发光    —— 粗边 + 低透明度，外扩量受 notifyGlowMax 封顶
// 所有几何量取 IslandTheme 基线（notifyEdgeW/notifyGlowW/notifyGlowMax），本文件不写魔法数；
// glow 现在是"粗边近似"不是真模糊 —— 真模糊要接 QtQuick.Effects MultiEffect，
// 透明窗口 + 每帧重绘的成本得实测后才换（登记在 docs/通知视觉基线-2026-12-05.md）。
Item {
    id: halo
    objectName: "islandNotifyHalo"

    property var th: null
    property color color: "#B3261E"   // 无主题时的预览回退（只有离屏探针会走到）
    property real radius: 10
    property real strength: 0.45

    // 由 IslandNotifyFx 的 storyboard 驱动：都是"外扩距离/粗细/透明度"
    property real ringInset: 0
    property real ringWidth: 0
    property real ringOpacity: 0
    property real glowOpacity: 0
    property real glowSpread: 0

    readonly property real edgeW:   halo.th ? halo.th.notifyEdgeW  : 1.5
    readonly property real glowW:   halo.th ? halo.th.notifyGlowW  : 6
    readonly property real glowMax: halo.th ? halo.th.notifyGlowMax : 22

    // ① 卡内柔光
    Rectangle {
        objectName: "notifyHaloGlow"
        anchors.fill: parent
        radius: halo.radius
        color: halo.color
        opacity: halo.glowOpacity * 0.035
    }
    // ③ 外发光：一层粗边，外扩量封顶 glowMax
    Rectangle {
        objectName: "notifyHaloOuter"
        anchors.fill: parent
        anchors.margins: -(Math.min(halo.glowSpread, halo.glowMax) * 0.55)
        radius: halo.radius + Math.min(halo.glowSpread, halo.glowMax) * 0.55
        color: "transparent"
        border.width: halo.glowW + Math.min(halo.glowSpread, halo.glowMax) * 0.9
        border.color: halo.color
        opacity: halo.glowOpacity * 0.42
    }
    // ② 描边：贴卡边，粗细不低于基线
    Rectangle {
        objectName: "notifyHaloEdge"
        anchors.fill: parent
        radius: halo.radius
        color: "transparent"
        border.width: Math.max(halo.edgeW, halo.ringWidth * 0.5)
        border.color: halo.color
        opacity: halo.ringOpacity
    }
    // ② 扩散环：从卡边往外推（动画本体，粗细/透明度都由 storyboard 给）
    Rectangle {
        objectName: "notifyHaloRing"
        anchors.fill: parent
        anchors.margins: -halo.ringInset
        radius: halo.radius + halo.ringInset
        color: "transparent"
        border.width: halo.ringWidth
        border.color: halo.color
        opacity: halo.ringOpacity * 0.85
    }

    function reset() {
        ringInset = 0
        ringWidth = 0
        ringOpacity = 0
        glowOpacity = 0
        glowSpread = 0
    }

    Component.onCompleted: reset()
}
