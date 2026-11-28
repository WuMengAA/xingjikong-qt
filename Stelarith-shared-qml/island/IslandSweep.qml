import QtQuick 2.15

// 灵动岛启动/展开扫光：自左到右的高亮，不等内容加载。
// 只画，不接鼠标事件。
// · 默认单次（展开用）：跑完一遍自动隐藏。
// · repeat=true（启动用）：一直循环，直到调用 stop() —— 由 IslandBootAnim
//   在初始化/预加载完成后收掉，再露出真实界面。
Item {
    id: sweep

    property color highlight: "#33FFFFFF"
    property color lineColor: "#99FFFFFF"
    property real radius: 18
    property var th: null
    property bool active: false
    property real progress: 1
    /** true = 循环扫，直到 stop()；false = 老行为，跑一遍即隐。 */
    property bool repeat: false
    /** 启动档稍慢一些，避免像频闪；展开档保持 durLong。 */
    property bool loading: false

    visible: active
    z: 2

    Rectangle {
        anchors.fill: parent
        radius: sweep.radius
        color: "transparent"
        clip: true

        Rectangle {
            id: band
            width: Math.max(120, parent.width * 0.42)
            height: parent.height
            x: -width + (parent.width + width) * sweep.progress
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: Qt.rgba(sweep.highlight.r, sweep.highlight.g, sweep.highlight.b, 0) }
                GradientStop { position: 0.42; color: sweep.highlight }
                GradientStop { position: 0.58; color: sweep.highlight }
                GradientStop { position: 1.0; color: Qt.rgba(sweep.highlight.r, sweep.highlight.g, sweep.highlight.b, 0) }
            }
        }

        Rectangle {
            width: 2
            height: parent.height
            x: band.x + band.width * 0.5
            color: sweep.lineColor
        }
    }

    NumberAnimation {
        id: anim
        target: sweep
        property: "progress"
        from: 0
        to: 1
        duration: sweep.loading ? 760 : (sweep.th ? sweep.th.durLong : 380)
        easing.type: sweep.loading ? Easing.InOutSine : Easing.OutCubic
        onFinished: {
            if (sweep.repeat) {
                sweep.progress = 0
                anim.start()
            } else {
                sweep.active = false
            }
        }
    }

    function fire() {
        active = true
        progress = 0
        anim.restart()
    }

    /** 启动档收尾：停掉循环并立即隐藏；展开档不调用。 */
    function stop() {
        repeat = false
        anim.stop()
        active = false
    }
}
