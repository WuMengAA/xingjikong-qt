import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic
import QtShadcn

// 侧栏导航项（shadcn 哲学：Design Token → Component → Composition）。
// 只做「图标 + 文字 + 选中态」，点击由外层 AdminMain 的 navModel 调度。
// 颜色/圆角/间距全部取 QtShadcnTheme 令牌；不写死任何色值。
Item {
    id: root

    property string iconName: ""
    property string label: ""
    property bool selected: false
    property bool dark: false
    signal activated()

    implicitWidth: 240
    implicitHeight: 40

    QtShadcnTheme { id: theme }

    readonly property color _bg: root.selected
        ? Qt.rgba(theme.primary.r, theme.primary.g, theme.primary.b, root.dark ? 0.22 : 0.10)
        : "transparent"
    readonly property color _fg: root.selected ? theme.primary : theme.mutedForeground

    Rectangle {
        anchors.fill: parent
        radius: theme.radius
        color: root._bg
        border.width: 0

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: theme.spacingMd
            anchors.rightMargin: theme.spacingMd
            spacing: theme.spacingSm

            ShadcnIcon {
                name: root.iconName
                size: 16
                color: root._fg
                Layout.alignment: Qt.AlignVCenter
            }
            ShadcnLabel {
                text: root.label
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignVCenter
                color: root._fg
                font.pixelSize: 14
            }
        }

        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: root.activated()
        }
    }
}
