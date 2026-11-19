// 灵动岛 · 收起把手（2026-11-19 用户点单，2026-11-20 改连体反圆角）
// 长在岛正下方：与岛**同色连体**的一个「下巴」，从岛底中央挤出；
// 两侧用反圆角（内凹弧）过渡，中央箭头随收起/弹出切向：
//   · 已收起（islandCapsule.minimized=true）→ 箭头朝下 ▼，点它恢复完整收起条；
//   · 已弹出（=false）→ 箭头朝上 ▲，点它缩成顶部小胶囊。
// 独立顶层 Window：岛本体窗口 mini 态仅 112×26，内联凸起会被裁掉（同 IslandHistoryOverlay 的做法）。
// 颜色取岛 idleBg 同值（IslandTheme.qml:35-36）⇒ 顶边与岛底叠 1px 后视觉连成一体。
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
        handle.y = Math.round(islandBottom - 1)   // 顶边与岛底叠 1px，视觉连体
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
            var neck = 26, shoulderY = 13, br = 8
            c.clearRect(0, 0, w, h)
            // 连体下巴：顶边窄（与岛底同宽的一段），两肩反圆角内凹（控制点朝下/朝外 ⇒ 酒窝凹陷），
            // 向下展开到整宽，底部普通圆角。整块同色填充 ⇒ 看上去是岛挤出来的一块。
            c.beginPath()
            c.moveTo(0, shoulderY)
            c.bezierCurveTo(neck, shoulderY, neck * 0.45, 0, neck, 0)         // 左肩内凹
            c.lineTo(w - neck, 0)                                             // 顶边窄段（接岛底）
            c.bezierCurveTo(w - neck * 0.45, 0, w - neck, shoulderY, w, shoulderY) // 右肩内凹
            c.lineTo(w, h - br)
            c.quadraticCurveTo(w, h, w - br, h)
            c.lineTo(br, h)
            c.quadraticCurveTo(0, h, 0, h - br)
            c.closePath()
            // 与岛 idleBg 同色（IslandTheme.qml:35-36）：浅 rgba(250,250,250,150/255)，深 rgba(20,20,20,140/255)
            c.fillStyle = handle._light ? "rgba(250,250,250,0.59)" : "rgba(20,20,20,0.55)"
            c.fill()
            // 中央箭头：收起态朝下（点它展开）/ 弹出态朝上（点它收起）；色取岛 idleFg
            c.fillStyle = handle._light ? "#161616" : "#fafafa"
            var mx = w / 2, my = h / 2 + 1, s = 6
            c.beginPath()
            if (handle.minimizedNow) {
                c.moveTo(mx - s, my - 3); c.lineTo(mx + s, my - 3); c.lineTo(mx, my + 3)
            } else {
                c.moveTo(mx - s, my + 3); c.lineTo(mx + s, my + 3); c.lineTo(mx, my - 3)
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
