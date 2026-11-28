import QtQuick 2.15

// 灵动岛 · 通知入场动效层（2026-11-17 · m07102「更多类型的通知动效」）
//
// 三档 severity 各有专属入场语言，一眼分轻重：
//   · remind（绿） —— 顶部光条轻滑入 + 一层极淡绿，约 370ms，不打断讲课
//   · inform（琥珀）—— 整面呼吸脉冲两次，约 640ms，提醒"请看一眼"
//   · urgent（红） —— 红色快闪三次 + 光条横向抖动，约 540ms，压住桌面
//
// 纯 QML、只画不判断：动效种类由 C++ 算好经 bridge.fxKind 注入，
// IslandRoot 在 on_NoticeTimeChanged 调 play(kind, sev)，本组件不碰网络/数据。
// kind=none（全局管控关闭）时不播任何入场动效。
// 覆盖层 clip 自身、enabled:false 不拦点击、不作用于 root ⇒ 不露窗口边、
// 不与几何 Behavior 打架；播放完 visible 归 false，常驻零开销。
// ⚠️ 时长走 IslandTheme dur* 令牌、曲线走 ease* 令牌（对齐 Arc ArcMotion），
//    回落值等于令牌浅色档，语义与主题一致（island-tasks 门禁第十二节）。
Item {
    id: fx
    objectName: "islandNotifyFx"
    property var th: null
    property string severity: ""

    // 令牌阶梯：从 th 取，viewer/离屏无 th 时回落等值（不是"更好看"的第二套值）
    readonly property int dInstant: fx.th ? fx.th.durInstant : 90
    readonly property int dXShort:  fx.th ? fx.th.durXShort  : 120
    readonly property int dShort:   fx.th ? fx.th.durShort   : 160
    readonly property int dMid:     fx.th ? fx.th.durMid     : 200
    readonly property int dLong:    fx.th ? fx.th.durLong    : 380

    // 统一曲线：走 IslandTheme（对齐 Arc ArcMotion.Easings），过渡平滑不抖
    readonly property var easeStandard: fx.th ? fx.th.easeStandard : [0.22, 1, 0.36, 1, 1, 1]
    readonly property var easeInOut:    fx.th ? fx.th.easeInOut    : [0.65, 0, 0.35, 1, 1, 1]

    clip: true
    visible: false
    enabled: false   // 只画不接事件：动效播放期间岛上的按钮照常可点

    readonly property color fxColor: {
        if (fx.severity === "urgent") return fx.th ? fx.th.severityColor("urgent") : "#B3261E"
        if (fx.severity === "inform") return fx.th ? fx.th.severityColor("inform") : "#C88C0A"
        return fx.th ? fx.th.severityColor("remind") : "#148C3C"
    }

    // 整面染色层
    Rectangle { id: wash; objectName: "notifyFxWash"; anchors.fill: parent; color: fx.fxColor; opacity: 0 }
    // 光条用纯坐标定位（不设 anchors）：动画要改 x/y，anchor 与显式坐标会互相覆盖。
    Rectangle {
        id: beam
        width: parent.width
        height: 4
        y: -4
        color: fx.fxColor
        opacity: 0
    }

    // C++ 单点裁决动效种类（fxKind）：QML 只读照播，不再拿 severity 自己解释（§10.9）。
    // kind 为 none/未传时回落按 sev 映射（兼容旧调用与 viewer 预览）。
    function play(kind, sev) {
        const k = (kind === "slide" || kind === "breathe" || kind === "flash")
                  ? kind : (sev === "urgent" ? "flash" : sev === "inform" ? "breathe" : "slide");
        if (k === "none") return
        aRemind.stop(); aInform.stop(); aUrgent.stop()
        fx.reset()
        fx.severity = sev
        fx.visible = true
        if (k === "slide") aRemind.start()
        else if (k === "breathe") aInform.start()
        else aUrgent.start()
    }

    function reset() {
        wash.opacity = 0
        beam.opacity = 0
        beam.y = -4
        beam.x = 0
    }

    function finish() {
        fx.reset()
        fx.visible = false
    }

    // remind：光条滑入淡出 + 极淡绿闪一下
    SequentialAnimation {
        id: aRemind
        ParallelAnimation {
            NumberAnimation { target: beam; property: "y"; from: -4; to: 0; duration: fx.dXShort; easing.type: Easing.Bezier; easing.bezierCurve: fx.easeStandard }
            NumberAnimation { target: beam; property: "opacity"; from: 0; to: 0.9; duration: fx.dXShort }
            NumberAnimation { target: wash; property: "opacity"; from: 0; to: 0.10; duration: fx.dXShort }
        }
        PauseAnimation { duration: fx.dInstant }
        ParallelAnimation {
            NumberAnimation { target: beam; property: "opacity"; to: 0; duration: fx.dShort }
            NumberAnimation { target: wash; property: "opacity"; to: 0; duration: fx.dShort }
        }
        ScriptAction { script: fx.finish() }
    }

    // inform：琥珀呼吸两次（loops 在内层，finish 只在外层末尾执行一次）
    SequentialAnimation {
        id: aInform
        SequentialAnimation {
            loops: 2
            NumberAnimation { target: wash; property: "opacity"; from: 0; to: 0.24; duration: fx.dShort; easing.type: Easing.Bezier; easing.bezierCurve: fx.easeInOut }
            NumberAnimation { target: wash; property: "opacity"; to: 0; duration: fx.dShort; easing.type: Easing.Bezier; easing.bezierCurve: fx.easeInOut }
        }
        ScriptAction { script: fx.finish() }
    }

    // urgent：红闪三次 + 光条横向抖动（两路并行，总时长取较长者）
    SequentialAnimation {
        id: aUrgent
        ParallelAnimation {
            SequentialAnimation {
                loops: 3
                NumberAnimation { target: wash; property: "opacity"; from: 0; to: 0.34; duration: fx.dInstant }
                NumberAnimation { target: wash; property: "opacity"; to: 0; duration: fx.dInstant }
            }
            SequentialAnimation {
                loops: 3
                NumberAnimation { target: beam; property: "x"; from: -5; to: 5; duration: fx.dInstant }
                NumberAnimation { target: beam; property: "x"; from: 5; to: -5; duration: fx.dInstant }
            }
        }
        ScriptAction { script: fx.finish() }
    }
}
