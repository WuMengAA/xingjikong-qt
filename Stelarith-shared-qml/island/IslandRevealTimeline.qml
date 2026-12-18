import QtQuick 2.15

// 状态栏 · 面内元素入场时间线（2026-11-28）
//
// 各形态（banner / mini / centered / fullscreen）共用一条进度：
//   icon → title → desc → extra（按钮/时间）依次错峰，避免整块一起蹦出来。
// 面只负责把 opacity / 位移绑到 iconP/titleP/...，不各自手写一套 SequentialAnimation。
// 时长走 IslandTheme dur* 令牌，由调用面传入。
Item {
    id: rev
    width: 0
    height: 0
    visible: false

    property real progress: 0
    property int duration: 420
    property int delay: 0
    property real distance: 8

    readonly property real iconP:  clamp(progress / 0.52)
    readonly property real titleP: clamp((progress - 0.10) / 0.55)
    readonly property real descP:  clamp((progress - 0.26) / 0.52)
    readonly property real extraP: clamp((progress - 0.40) / 0.48)

    function clamp(v) { return Math.max(0, Math.min(1, v)) }
    function offset(p) { return (1 - p) * rev.distance }
    function play() { anim.restart() }
    function stop() { anim.stop() }
    function reset() { anim.stop(); rev.progress = 0 }

    SequentialAnimation {
        id: anim
        PauseAnimation { duration: rev.delay }
        NumberAnimation {
            target: rev
            property: "progress"
            from: 0
            to: 1
            duration: rev.duration
            easing.type: Easing.OutCubic
        }
    }
}
