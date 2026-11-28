import QtQuick 2.15

// 灵动岛展开扫光：点开那一刻先给一条自左到右的高亮，不等内容加载。
// 只画，不接鼠标事件；内容随后到位时扫光已经跑过，不会盖住真实界面。
Item {
    id: sweep

    property color highlight: "#33FFFFFF"
    property color lineColor: "#99FFFFFF"
    property real radius: 18
    property var th: null
    property bool active: false
    property real progress: 1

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
        duration: sweep.th ? sweep.th.durLong : 380
        easing.type: Easing.OutCubic
    }

    onProgressChanged: if (progress >= 1) active = false

    function fire() {
        active = true
        progress = 0
        anim.restart()
    }
}
