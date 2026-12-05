// arc:Card —— 卡面 = ShadcnCard(Default 24 内边距)，口径对齐 examples/showcase/pages/CardPage.qml，
// 标题/描述直接用 ShadcnCardTitle(16 medium) / ShadcnCardDescription(14 muted) ——
// 与设置页、插件页同一套字阶与内边距，不再自造 18 bold。
// 公开 API（th / title / description / 默认 content / footer / showFooter）不变。
import QtQuick
import QtShadcn

Item {
    id: root

    property var th: null
    property string title: ""
    property string description: ""
    default property alias content: _body.data
    property alias footer: _footer.data
    property bool showFooter: false

    // 与 ShadcnCard.Default 的 padding(24) 对齐；高度按 Column implicitHeight 递推
    // （不用 childrenRect：多层互推会触发 polish 死循环）。
    readonly property real _pad: 24
    implicitHeight: _col.implicitHeight + 2 * _pad
    implicitWidth: 320

    // 卡面底板：唯一真源 ShadcnCard；shadow:false —— 几十张卡的页面省掉每卡一个离屏层
    ShadcnCard {
        anchors.fill: parent
        shadow: false
    }

    Column {
        id: _col
        x: root._pad
        y: root._pad
        width: root.width - 2 * root._pad
        spacing: 0

        ShadcnCardTitle {
            visible: root.title !== ""
            width: parent.width
            text: root.title
        }
        ShadcnCardDescription {
            visible: root.description !== ""
            width: parent.width
            text: root.description
            topPadding: 6
        }

        // 与 shadcn 卡一致：Header → Content 的间距 = 内边距档（24）
        Column {
            id: _body
            width: parent.width
            spacing: 4
            topPadding: 20
        }

        Column {
            id: _footer
            visible: root.showFooter
            width: parent.width
            spacing: 8
            topPadding: 20
        }
    }
}
