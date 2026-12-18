import QtQuick 2.15
import "."

// 状态栏 · 通知遮罩入场（2026-11-28）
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
    readonly property int _dInstant: th ? th.durInstant : 90
    readonly property int _dXShort: th ? th.durXShort : 120
    readonly property int _dShort:  th ? th.durShort : 160
    readonly property int _dMid:    th ? th.durMid : 200
    readonly property int _dXLong:  th ? th.durXLong : 600
    // 接力起飞：x/y 不直接做 NumberAnimation（运行动态改 to 在 Qt 里会判成 already-finished），
    // 改成动画一个 0→1 进度，bell 的 x/y 绑定插值。
    property bool _handoff: false
    property real _flyT: 0
    property real _startX: 0
    property real _startY: 0
    property real _endX: 0
    property real _endY: 0
    // 内容键：同分钟第二条 / 点过历史后 noticeTime 不变，靠 title|desc|severity 区分。
    property string noticeKey: ""
    property string _playedKey: ""
    signal finished()
    signal started()

    visible: playing || wash.opacity > 0.001

    onNoticeKeyChanged: {
        if (noticeKey === "") { _playedKey = ""; return }
        if (noticeKey === _playedKey || playing) return
        _playedKey = noticeKey
        Qt.callLater(rootMask.play)   // 等 icon/target 绑定落定再起播
    }

    function play(name) {
        if (name !== undefined && name !== null && String(name).length > 0) icon = name
        wash.opacity = 0
        bell.opacity = 0
        bell.scale = 0.72
        bell.rotation = 0
        _handoff = false
        _flyT = 0
        playing = true
        swing.stop()
        bellIconSlot.stop()
        started()
        seq.restart()
    }
    function _beginIcon() {
        if (!bellIconSlot.play(icon)) swing.restart()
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

    Item {
        id: bell
        objectName: "noticeMaskBell"
        width: 40
        height: 40
        x: rootMask._handoff ? (rootMask._startX + (rootMask._endX - rootMask._startX) * rootMask._flyT)
                             : (rootMask.width - width) / 2
        y: rootMask._handoff ? (rootMask._startY + (rootMask._endY - rootMask._startY) * rootMask._flyT)
                             : (rootMask.height - height) / 2
        opacity: 0
        scale: 0.72
        transformOrigin: Item.Center

        MotionIconSlot {
            id: bellIconSlot
            anchors.centerIn: parent
            name: rootMask.icon
            tint: rootMask.th ? (rootMask.th.light ? "#1A1A1A" : "#FAFAFA") : "#FAFAFA"
            px: 40
        }
    }

    SequentialAnimation {
        id: seq
        NumberAnimation { target: wash; property: "opacity"; from: 0; to: 1; duration: rootMask._dInstant; easing.type: Easing.OutCubic }
        PauseAnimation { duration: rootMask._dXShort }
        ParallelAnimation {
            NumberAnimation { target: bell; property: "opacity"; from: 0; to: 1; duration: rootMask._dShort; easing.type: Easing.OutCubic }
            NumberAnimation { target: bell; property: "scale"; from: 0.72; to: 1; duration: rootMask._dShort; easing.type: Easing.OutCubic }
        }
        ScriptAction { script: rootMask._beginIcon() }
        PauseAnimation { duration: rootMask._dXLong }
        // 起飞前记当前位置与正片铃铛落点；只动画 0→1 进度，bell.x/y 由绑定插值。
        ScriptAction { script: {
            rootMask._startX = bell.x
            rootMask._startY = bell.y
            rootMask._endX = (rootMask.targetX > 0) ? rootMask.targetX - bell.width / 2 : bell.x
            rootMask._endY = (rootMask.targetY > 0) ? rootMask.targetY - bell.height / 2 : bell.y
            rootMask._flyT = 0
            rootMask._handoff = true
        } }
        ParallelAnimation {
            NumberAnimation { target: rootMask; property: "_flyT"; from: 0; to: 1; duration: rootMask._dMid; easing.type: Easing.InOutCubic }
            NumberAnimation { target: bell; property: "scale"; from: 1; to: 0.85; duration: rootMask._dMid; easing.type: Easing.InOutCubic }
        }
        NumberAnimation { target: wash; property: "opacity"; to: 0; duration: rootMask._dMid; easing.type: Easing.InCubic }
        ScriptAction { script: {
            bellIconSlot.stop()
            swing.stop()
            rootMask.playing = false
            rootMask._handoff = false
            rootMask.finished()
        } }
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
