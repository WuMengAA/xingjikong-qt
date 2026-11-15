// 初始化页的「这一步不替你做的事」卡。
// 抽出来只为让 SetupPage.qml 守住 §10.5 的 200 行红线，行为一字未改。
import QtQuick 2.15
import "../arc" as Arc

Item {
    id: root
    property var th: null
    property var notes: []
    implicitHeight: card.implicitHeight

    Arc.ArcCard {
        id: card
        width: root.width
        th: root.th
        title: "这一步不替你做的事"
        Column {
            width: parent.width
            spacing: 4
            Repeater {
                model: root.notes
                delegate: Text {
                    required property var modelData
                    width: parent.width
                    wrapMode: Text.Wrap
                    text: "· " + modelData
                    color: root.th.c("TextSecondary")
                    font.pixelSize: root.th.design("TypeSM")
                    font.family: "Microsoft YaHei"
                    renderType: Text.NativeRendering
                }
            }
        }
    }
}
