// 鲸鱼台词气泡（2026-12-19 从 WhaleMascot.qml 外移，压低母文件规模）。
import QtQuick 2.15

Rectangle {
    id: bubbleBox
    property var theme: null
    property bool light: false
    property string text: ""
    readonly property bool shown: text !== ""
    visible: shown
    opacity: shown ? 1 : 0
    width: Math.min(bubbleLabel.implicitWidth + 16, 280)
    height: bubbleLabel.implicitHeight + 8
    radius: height / 2
    color: light ? "#FFFFFF" : "#2A2A2A"
    border.width: 1
    border.color: light ? "#E0E0E0" : "#3C3C3C"

    // 2026-10-18：气泡过渡全部走令牌（原硬编码 180/120/120）
    Behavior on opacity {
        NumberAnimation { duration: bubbleBox.theme ? bubbleBox.theme.durShort : 180; easing.type: Easing.OutQuad }
    }
    Behavior on height { NumberAnimation { duration: bubbleBox.theme ? bubbleBox.theme.durXShort : 120 } }
    Behavior on width  { NumberAnimation { duration: bubbleBox.theme ? bubbleBox.theme.durXShort : 120 } }

    // 气泡小尾巴（指向鲸鱼）
    Canvas {
        anchors.top: parent.bottom
        anchors.horizontalCenter: parent.horizontalCenter
        width: 8; height: 5
        onPaint: {
            var c = getContext("2d")
            c.reset(); c.beginPath()
            c.moveTo(0, 0); c.lineTo(width, 0); c.lineTo(width / 2, height)
            c.closePath()
            c.fillStyle = bubbleBox.light ? "#FFFFFF" : "#2A2A2A"
            c.fill()
        }
    }

    Text {
        id: bubbleLabel
        anchors.centerIn: parent
        text: bubbleBox.text
        color: bubbleBox.light ? "#161616" : "#FAFAFA"
        font.pixelSize: bubbleBox.theme ? bubbleBox.theme.fsNote : 12
        wrapMode: Text.WrapAtWordBoundaryOrAnywhere
        elide: Text.ElideRight
        maximumLineCount: 2
    }
}