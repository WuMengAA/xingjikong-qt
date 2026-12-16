import QtQuick 2.15
import "."

// 灵动岛 · 组件面板「时钟」（2026-12-16）
// 与日期面分开：日期面只留日期/周次，时钟面只画当前时刻。
// 精度由 island_tune 面 10 → showSeconds 决定（与收起条时钟槽同一选项）。
Item {
    id: face

    property var th: null
    property var info: ({})

    readonly property bool showSeconds: info.showSeconds === true
    property string now: ""

    Timer {
        interval: face.showSeconds ? 1000 : 500
        repeat: true
        running: true
        triggeredOnStart: true
        onTriggered: face.now = Qt.formatTime(new Date(), face.showSeconds ? "HH:mm:ss" : "HH:mm")
    }

    Text {
        anchors.centerIn: parent
        text: face.now
        color: face.th ? face.th.fg : "#FAFAFA"
        // 与日期面的时间同口径（30px Medium），不随面缩放二次换算。
        font.pixelSize: 30
        font.weight: Font.Medium
    }
}