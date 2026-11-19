// 灵动岛 · 收起把手（2026-11-19 用户点单）
// 长在岛正下方：一条「反圆角倒角」的凸起，中央箭头随收起/弹出切向。
//   · 已收起（islandCapsule.minimized=true）→ 箭头朝下 ▼，点它恢复完整收起条；
//   · 已弹出（=false）→ 箭头朝上 ▲，点它缩成顶部小胶囊。
// 独立顶层 Window：岛本体窗口 mini 态仅 112×26，内联凸起会被裁掉（同 IslandHistoryOverlay 的做法）。
// 定位不依赖 mapToGlobal：岛永远顶部居中，x = 屏宽中点，y = 岛底（由 minimized 推出两种高度）。
// 纯净 UI（§10.9）：只读 islandCapsule.minimized，动作只调 islandCapsule.minimize()/restore()。
import QtQuick 2.15
import QtQuick.Window 2.15
pragma ComponentBehavior: Bound

Window {
    id: handle
    visible: false
    width: 148
    height: 26
    flags: Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint | Qt.Tool
    color: "transparent"

    // 深浅色自给自足读 bridge.light（context property 全局可见，§10.9 只读不改）
    readonly property bool _light: (typeof bridge !== "undefined" && bridge) ? !!bridge.light : false
    Connections { target: (typeof bridge !== "undefined" && bridge) ? bridge : null; function onChanged() { cv.requestPaint() } }
    readonly property bool minimizedNow: (typeof islandCapsule !== "undefined" && islandCapsule)
                                          ? !!islandCapsule.minimized : false

    // 岛底屏幕 y：mini=顶 1% + 26；完整=顶 8 + 38（与 island.cpp geometryForIdle 同口径）
    function place() {
        var islandBottom = handle.minimizedNow
                ? Math.max(4, Screen.height / 100) + 26
                : 8 + 38
        handle.x = Math.round(Screen.width / 2 - handle.width / 2)
        handle.y = Math.round(islandBottom - 1)   // 与岛底叠 1px，视觉上连成一体
    }

    Component.onCompleted: { place(); handle.visible = true }
    onMinimizedNowChanged: { place(); cv.requestPaint() }

    // 几何动画/切屏期间跟随（成本低，250ms 一次）
    Timer { interval: 250; running: handle.visible; repeat: true; onTriggered: handle.place() }

    Canvas {
        id: cv
        anchors.fill: parent
        onPaint: {
            var c = getContext("2d")
            var w = handle.width, h = handle.height
            var nr = 9, cr = 9
            c.clearRect(0, 0, w, h)
            // 长凸起：顶部两角「反圆角」（控制点落在形状内侧 → 内凹），底部普通圆角
            c.beginPath()
            c.moveTo(nr, 0)
            c.lineTo(w - nr, 0)
            c.quadraticCurveTo(w - nr, nr * 0.55, w, nr)
            c.lineTo(w, h - cr)
            c.quadraticCurveTo(w, h, w - cr, h)
            c.lineTo(cr, h)
            c.quadraticCurveTo(0, h, 0, h - cr)
            c.lineTo(0, nr)
            c.quadraticCurveTo(nr, nr * 0.55, nr, 0)
            c.closePath()
            c.fillStyle = handle._light ? "#F2F3F5" : "#262631"
            c.fill()
            // 中央箭头：收起态朝下（点它展开）/ 弹出态朝上（点它收起）
            c.fillStyle = handle._light ? "#33343A" : "#E8E8ED"
            var mx = w / 2, my = h / 2, s = 5
            c.beginPath()
            if (handle.minimizedNow) {
                c.moveTo(mx - s, my - 2); c.lineTo(mx + s, my - 2); c.lineTo(mx, my + 3)
            } else {
                c.moveTo(mx - s, my + 3); c.lineTo(mx + s, my + 3); c.lineTo(mx, my - 2)
            }
            c.closePath()
            c.fill()
        }
    }

    MouseArea {
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        onClicked: {
            if (typeof islandCapsule === "undefined" || !islandCapsule) return
            if (handle.minimizedNow) islandCapsule.restore()
            else islandCapsule.minimize()
        }
    }
}
