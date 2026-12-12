// 灵动岛 · 收起把手（2026-11-19 用户点单，2026-12-09 收敛为小胶囊）
// 旧版是 148×26 的连体反圆角下巴，在 680 宽收起条下像整条抽屉，最小化时比岛还宽。
// 现在只在「空闲」时显示：64×14 透明命中区里画 40×8 胶囊 + 方向箭头。
//
// 2026-12-13（用户点单重构为「卷帘」）：
//   · 常态箭头朝**上**（提示：点它把岛收上去）；
//   · 点击后岛整体向上平移出屏（island.cpp geometryForIdle 的 mini 分支 y<0），
//     屏上只剩这枚把手，箭头转**下**（提示：点它放下来）；
//   · 恢复走 islandCapsule.restore()，岛从上沿滑回。
//   旧的「缩成 112×26 小胶囊」路径已被卷帘取代 —— 屏上不再出现第二个岛。
import QtQuick 2.15
import QtQuick.Window 2.15
pragma ComponentBehavior: Bound

Window {
    id: handle
    width: 64
    height: 14
    flags: Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint | Qt.Tool
    color: "transparent"

    // 深浅色自给自足读 bridge.light（context property 全局可见，§10.9 只读不改）
    readonly property bool _light: (typeof bridge !== "undefined" && bridge) ? !!bridge.light : false
    readonly property bool _idle: (typeof bridge !== "undefined" && bridge) ? !!bridge.idle : true
    readonly property bool _expanded: (typeof bridge !== "undefined" && bridge) ? !!bridge.expanded : false
    // 最小化状态唯一真源是 bridge.minimized（islandCapsule 只有动作，没有状态属性）。
    readonly property bool minimizedNow: (typeof bridge !== "undefined" && bridge)
                                          ? !!bridge.minimized : false
    property bool hovered: false

    // 2026-12-13：最小化（卷起）时把手必须留在屏顶 —— 它是唯一能点回来的入口。
    visible: _idle && !_expanded
    onVisibleChanged: if (visible) { place(); cv.requestPaint() }
    Connections {
        target: (typeof bridge !== "undefined" && bridge) ? bridge : null
        function onChanged() { handle.place(); cv.requestPaint() }
    }

    // 岛底屏幕 y：与 island.cpp geometryForIdle 同口径（顶 y=8；完整条 38）。
    // 卷起时岛整个在屏外，把手贴屏顶 y=0。
    function place() {
        var islandBottom = 8 + 38
        handle.x = Math.round(Screen.width / 2 - handle.width / 2)
        handle.y = handle.minimizedNow ? 0 : Math.round(islandBottom - 1)   // 顶边与岛底叠 1px
    }

    Component.onCompleted: { place(); cv.requestPaint() }

    // 几何动画/切屏期间跟随（成本低，250ms 一次）
    Timer { interval: 250; running: handle.visible; repeat: true; onTriggered: handle.place() }

    Canvas {
        id: cv
        anchors.fill: parent
        onPaint: {
            var c = getContext("2d")
            var w = handle.width, h = handle.height
            var pw = handle.hovered ? 48 : 40, ph = 8, py = 3, br = 4
            c.clearRect(0, 0, w, h)
            // 不再是连体下巴：只画一枚居中胶囊，像抽屉的短拉手。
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
            c.fillStyle = handle._light ? "rgba(250,250,250,0.59)" : "rgba(20,20,20,0.55)"
            c.fill()
            // 箭头：常态朝上（点它收起），卷起态朝下（点它放下）。
            c.strokeStyle = handle._light ? "rgba(22,22,22,0.75)" : "rgba(250,250,250,0.78)"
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
