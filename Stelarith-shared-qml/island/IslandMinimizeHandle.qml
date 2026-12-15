// 灵动岛 · 收起把手（2026-11-19 用户点单，2026-12-13 收敛为卷帘药丸）
//
// 形态：64×14 透明命中区里画 56×12 的胶囊（hover 60）+ 方向箭头；默认 alpha≈25%。
//
// 2026-12-13 用户点单（三次纠偏，方向定稿）：
//   · **常态**：箭头朝**上**（点它把岛收上去）；
//   · **收起态**：箭头朝**下**（点它把岛放下来）；
//   · 判据只用 bridge.minimized —— 上一轮拿 bridge.idle 判，结果两头全反
//     （用户原话「上下反了不符合逻辑」）。idle 只表示「没有通知/任务」，正常态和收起态
//     都可能是 true，天然区分不了这两件事。
import QtQuick 2.15
import QtQuick.Window 2.15
pragma ComponentBehavior: Bound

Window {
    id: handle
    width: 64
    height: 14
    flags: Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint | Qt.Tool
    color: "transparent"

    readonly property bool _light: (typeof bridge !== "undefined" && bridge) ? !!bridge.light : false
    readonly property bool _idle: (typeof bridge !== "undefined" && bridge) ? !!bridge.idle : true
    readonly property bool _expanded: (typeof bridge !== "undefined" && bridge) ? !!bridge.expanded : false
    // 收起与否的唯一真源。minimize() 里 setMinimized(true)、restore() 里 setMinimized(false)，
    // 两条路径都会走到 m_minimized 赋值；通知/OTA 打断最小化时 C++ 会清掉 m_miniResume。
    readonly property bool minimizedNow: (typeof bridge !== "undefined" && bridge)
                                          ? !!bridge.minimized : false
    property bool hovered: false

    // 常态与收起态都要这枚把手：一个是「收上去」入口，一个是「放下来」入口。
    visible: (_idle && !_expanded) || minimizedNow
    onVisibleChanged: if (visible) { place(); cv.requestPaint() }
    Connections {
        target: (typeof bridge !== "undefined" && bridge) ? bridge : null
        function onChanged() { handle.place(); cv.requestPaint() }
    }

    // 常态：顶 y=8、高 38 ⇒ 底 45，把手顶边叠 1px 放 44。
    // 收起：贴顶精简条 y=2、高 26 ⇒ 底 28，把手放 27。
    function place() {
        handle.x = Math.round(Screen.width / 2 - handle.width / 2)
        handle.y = handle.minimizedNow ? 32 : 44
    }

    Component.onCompleted: { place(); cv.requestPaint() }

    Timer { interval: 250; running: handle.visible; repeat: true; onTriggered: handle.place() }

    Canvas {
        id: cv
        anchors.fill: parent
        onPaint: {
            var c = getContext("2d")
            var w = handle.width, h = handle.height
            // 网页端演示那种：56×12 药丸（hover 60），极淡中性底 + 次级灰箭头。
            var pw = handle.hovered ? 60 : 56, ph = 12, py = 1, br = 6
            c.clearRect(0, 0, w, h)
            var px = (w - pw) / 2
            c.beginPath()
            c.moveTo(px + br, py)
            c.lineTo(px + pw - br, py)
            c.quadraticCurveTo(px + pw, py, px + pw, py + br)
            c.lineTo(px + pw, py + ph - br)
            c.quadraticCurveTo(px + pw, py + ph, px + pw - br, py + ph)
            c.lineTo(px + br, py + ph)
            c.quadraticCurveTo(px, py + ph, px, py + ph - br)
            c.lineTo(px, py + br)
            c.quadraticCurveTo(px, py, px + br, py)
            c.closePath()
            c.fillStyle = handle._light ? "rgba(0,0,0,0.07)" : "rgba(255,255,255,0.10)"
            c.fill()
            // 箭头：常态朝上（收起），收起态朝下（放下）。
            c.strokeStyle = handle._light ? "rgba(60,60,68,0.62)" : "rgba(141,141,151,0.95)"
            c.lineWidth = 1.6
            c.lineCap = "round"
            c.lineJoin = "round"
            var mx = w / 2, my = py + ph / 2
            c.beginPath()
            if (handle.minimizedNow) {
                c.moveTo(mx - 4, my - 2); c.lineTo(mx, my + 1.5); c.lineTo(mx + 4, my - 2)
            } else {
                c.moveTo(mx - 4, my + 2); c.lineTo(mx, my - 1.5); c.lineTo(mx + 4, my + 2)
            }
            c.stroke()
        }
    }

    MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onEntered: { handle.hovered = true; cv.requestPaint() }
        onExited: { handle.hovered = false; cv.requestPaint() }
        onClicked: {
            if (typeof islandCapsule === "undefined" || !islandCapsule) return
            if (handle.minimizedNow) islandCapsule.restore()
            else islandCapsule.minimize()
        }
    }
}

