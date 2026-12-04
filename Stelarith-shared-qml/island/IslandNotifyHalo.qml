import QtQuick 2.15

// 灵动岛 · 通知泛光与描边层（2026-12-04 · 用户点单「发光/泛光/描边，幅度要递增」）
//
// 三件东西叠出"发光的边"，不是一条硬描边：
//   ① 卡内柔光 —— 极淡的同色填充，让整卡"亮起来"而不是"被刷漆"（wash 已降到 0.02~0.12）
//   ② 贴边描边 —— 固定在卡边的一条实边，通知一亮就先起这条线（edge）
//   ③ 外扩泛光 —— ripple 从卡边往外推 + 粗边低透明度模拟光晕（无 blur，逐帧便宜）
// ringInset/glowSpread 都是**向外**为正：动画让它们从 0 长到 N，就是"一圈圈往外放大"。
// 只画不判断：播哪种语言由 C++ 的 fxKind 决定；strength 由档位映射，参数随它放大。
Item {
    id: halo
    objectName: "islandNotifyHalo"

    property var th: null
    property color color: "#B3261E"
    property real radius: 18
    property real strength: 0.45

    // 由 IslandNotifyFx 的 storyboard 驱动；都是"外扩距离/粗细/透明度"
    property real ringInset: 0
    property real ringWidth: 0
    property real ringOpacity: 0
    property real glowOpacity: 0
    property real glowSpread: 0

    // ① 卡内柔光：低透明度同色填充
    Rectangle {
        objectName: "notifyHaloGlow"
        anchors.fill: parent
        radius: halo.radius
        color: halo.color
        opacity: halo.glowOpacity * 0.035
    }
    // ② 贴边描边：固定卡边，最亮最细（"描边"就是这条）
    Rectangle {
        objectName: "notifyHaloEdge"
        anchors.fill: parent
        radius: halo.radius
        color: "transparent"
        border.width: Math.max(1, halo.ringWidth * 0.5)
        border.color: halo.color
        opacity: halo.ringOpacity
    }
    // ③ 外扩泛光：粗边 + 很低透明度，随 glowSpread 越推越远越淡
    Rectangle {
        objectName: "notifyHaloOuter"
        anchors.fill: parent
        anchors.margins: -(halo.glowSpread * 0.55)
        radius: halo.radius + halo.glowSpread * 0.55
        color: "transparent"
        border.width: 6 + halo.glowSpread * 0.9
        border.color: halo.color
        opacity: halo.glowOpacity * 0.42
    }
    // ③ 扩散环：从卡边往外推，越推越粗越淡（"幅度递增"的那条曲线）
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
