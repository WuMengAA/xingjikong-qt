import QtQuick 2.15
import "."

// 灵动岛 · 通知遮罩入场（2026-11-28）
// 用户口径：岛面先铺一层纯色遮罩（深色主题黑 / 浅色主题白）→ 遮罩上只出现铃铛
// → 铃铛摇完退场 → 遮罩退场 → 标题/正文才出现。遮罩本身不接事件。
Item {
    id: rootMask
    objectName: "noticeMask"
    z: 100
    property var th: null
    property string icon: "bell"
    property bool playing: false
    property real targetX: -1   // 正片铃铛中心（root 坐标）；-1 = 不接力
    property real targetY: -1
    signal finished()

    visible: playing || wash.opacity > 0.001

    function play(name) {
        icon = (name && name.length > 0) ? name : "bell"
        wash.opacity = 0
        bell.opacity = 0
        bell.scale = 0.72
        bell.rotation = 0
        playing = true
        seq.restart()
    }

    IslandSurface {
        id: wash
        objectName: "noticeMaskWash"
        anchors.fill: parent
        radius: 24
        superness: 5
        fillColor: rootMask.th ? (rootMask.th.light ? "#F7F7F7" : "#0B0B0B") : "#0B0B0B"
        opacity: 0
    }

    SvgIcon {
        id: bell
        objectName: "noticeMaskBell"
        name: rootMask.icon
        tint: rootMask.th ? (rootMask.th.light ? "#1A1A1A" : "#FAFAFA") : "#FAFAFA"
        px: 40
        opacity: 0
        scale: 0.72
        transformOrigin: Item.Center
    }

    SequentialAnimation {
        id: seq
        NumberAnimation { target: wash; property: "opacity"; from: 0; to: 1; duration: 60; easing.type: Easing.OutCubic }
        PauseAnimation { duration: 120 }
        ScriptAction { script: { bell.x = (rootMask.width - bell.width) / 2; bell.y = (rootMask.height - bell.height) / 2 } }
        ParallelAnimation {
            NumberAnimation { target: bell; property: "opacity"; from: 0; to: 1; duration: 140; easing.type: Easing.OutCubic }
            NumberAnimation { target: bell; property: "scale"; from: 0.72; to: 1; duration: 160; easing.type: Easing.OutCubic }
        }
        ScriptAction { script: swing.restart() }
        PauseAnimation { duration: 600 }
        ParallelAnimation {
            NumberAnimation { target: bell; property: "x"; to: (rootMask.targetX > 0) ? rootMask.targetX - bell.width / 2 : bell.x; duration: 220; easing.type: Easing.InOutCubic }
            NumberAnimation { target: bell; property: "y"; to: (rootMask.targetY > 0) ? rootMask.targetY - bell.height / 2 : bell.y; duration: 220; easing.type: Easing.InOutCubic }
            NumberAnimation { target: bell; property: "scale"; to: 0.85; duration: 220; easing.type: Easing.InOutCubic }
        }
        NumberAnimation { target: wash; property: "opacity"; to: 0; duration: 180; easing.type: Easing.InCubic }
        ScriptAction { script: { rootMask.playing = false; rootMask.finished() } }
    }

    SequentialAnimation {
        id: swing
        loops: 2
        NumberAnimation { target: bell; property: "rotation"; from: 0; to: -12; duration: 65; easing.type: Easing.InOutSine }
        NumberAnimation { target: bell; property: "rotation"; from: -12; to: 10; duration: 80; easing.type: Easing.InOutSine }
        NumberAnimation { target: bell; property: "rotation"; from: 10; to: -8; duration: 80; easing.type: Easing.InOutSine }
        NumberAnimation { target: bell; property: "rotation"; from: -8; to: 0; duration: 75; easing.type: Easing.InOutSine }
    }
}
