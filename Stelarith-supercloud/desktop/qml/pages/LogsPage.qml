// 日志页：只读末尾 N 行。不做自动滚到底 —— 自动滚会让人看不清正在刷的那几行，
// 而日志页最常见的动作恰恰是"盯住某一行"。真要看末尾有一个按钮。
import QtQuick 2.15
import "../arc" as Arc

Item {
    id: root
    property var th: null
    signal navigate(string key)

    property int lines: 200
    property bool atEnd: false

    Column {
        x: 28; y: 20
        width: root.width - 56
        spacing: 14

        Arc.ArcPageHeader {
            th: root.th
            title: "服务日志"
            subtitle: "云端进程 stdout 的末尾 " + root.lines + " 行"
        }

        Row {
            spacing: 10
            Arc.ArcButton {
                th: root.th; text: "刷新"; variant: "secondary"; size: "sm"
                enabled: !Backend.busy
                onClicked: Backend.refresh()
            }
            Arc.ArcButton {
                th: root.th; text: "跳到底部"; variant: "ghost"; size: "sm"
                onClicked: root.atEnd = true
            }
            Arc.ArcButton {
                th: root.th; text: "回到顶部"; variant: "ghost"; size: "sm"
                onClicked: root.atEnd = false
            }
        }

        Rectangle {
            width: parent.width
            height: root.height - 160
            radius: root.th.t4(root.th.design("RadiusPanel"), 0)
            color: root.th.c("Surface")
            border.width: root.th.design("EdgeThickness")
            border.color: root.th.c("Border")
            clip: true

            Flickable {
                id: _flick
                anchors.fill: parent
                anchors.margins: 12
                contentWidth: _txt.width
                contentHeight: _txt.height
                boundsBehavior: Flickable.StopAtBounds
                onContentHeightChanged: if (root.atEnd) contentY = Math.max(0, contentHeight - height)

                Text {
                    id: _txt
                    width: _flick.width
                    renderType: Text.NativeRendering
                    font.family: "Consolas"
                    font.pixelSize: 12
                    wrapMode: Text.WrapAnywhere
                    color: root.th.c("TextSecondary")
                    text: Backend.cloudLog !== "" ? Backend.cloudLog : "（还没有日志）"
                }
            }
        }
    }
}
