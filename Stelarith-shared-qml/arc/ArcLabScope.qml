pragma ComponentBehavior: Bound
// ArcLabScope.qml —— 通用权限链条。标题/说明居中成一列，状态在右中。
import QtQuick 2.15

Item {
    id: root
    property var th: null
    property var scope: []
    implicitHeight: _col.implicitHeight

    Column {
        id: _col
        width: root.width
        spacing: 6

        Repeater {
            model: root.scope
            delegate: Rectangle {
                id: scopeRow
                required property var modelData
                width: root.width
                height: 52
                radius: 5
                color: scopeRow.modelData.allowed
                    ? root.th.fade(root.th.c('Success'), 0.12)
                    : root.th.fade(root.th.c('Danger'), 0.12)

                Column {
                    anchors.left: parent.left
                    anchors.leftMargin: 10
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - 90
                    spacing: 2
                    Text {
                        renderType: Text.NativeRendering
                        width: parent.width
                        elide: Text.ElideRight
                        text: scopeRow.modelData.title
                        color: root.th.c('Foreground')
                        font.pixelSize: root.th.design('TypeSM')
                        font.family: 'Segoe UI'
                    }
                    Text {
                        renderType: Text.NativeRendering
                        width: parent.width
                        elide: Text.ElideRight
                        text: scopeRow.modelData.note
                        color: root.th.c('TextMuted')
                        font.pixelSize: root.th.design('TypeXS')
                        font.family: 'Segoe UI'
                    }
                }
                Text {
                    renderType: Text.NativeRendering
                    anchors.right: parent.right
                    anchors.rightMargin: 10
                    anchors.verticalCenter: parent.verticalCenter
                    text: scopeRow.modelData.allowed ? '允许' : '关闭'
                    color: scopeRow.modelData.allowed ? root.th.c('Success') : root.th.c('Danger')
                    font.pixelSize: root.th.design('TypeSM')
                    font.family: 'Segoe UI'
                }
            }
        }
    }
}
