// ⚠️ arc-lite 白名单副本：由 ../arc/ArcCard.qml 复制；改 arc 原件后需同步本文件。
// arc:Card —— CardTheme.axaml 真值：CornerRadius RadiusPanel(26)、1px Border、ContentPadding 20、
// 标题 TypeBase Medium 行高 23.4、描述上距 8、内容与标题间距 8、页脚上距 20。
// 高度用 height 绑定 Column（不用 childrenRect：多层 childrenRect 互推会触发 polish 死循环）。
import QtQuick 2.15

Rectangle {
    id: root

    property var th: null
    property string title: ""
    property string description: ""
    default property alias content: _body.data
    property alias footer: _footer.data
    property bool showFooter: false

    // ── th 判空兜底（2026-11-23）────────────────────────────────────
    // 原实现直接 th.pad(...)，th 为 null 时整组属性抛 "Cannot call method of null"，
    // 组件渲染成空壳且刷一屏 TypeError。谁会把 th 传成 null？忘了传的页面、
    // 或页面在 th 就绪前先建了子组件（实测：清掉过期 qmlc 后课表页一次刷 14 条）。
    // 兜底取与令牌浅色档接近的中性值，看得见但不假装是对的配色。
    readonly property real _pad: th ? th.pad(th.n("card","ContentPadding")) : 20

    implicitHeight: _col.implicitHeight + 2 * _pad
    radius: th ? th.t4(th.design("RadiusPanel"), 0) : 16
    color: th ? th.c("Surface") : "#FFFFFF"
    border.width: th ? th.design("EdgeThickness") : 1
    border.color: th ? th.c("Border") : "#E0E0E4"

    Column {
        id: _col
        x: root._pad
        y: root._pad
        width: root.width - 2 * root._pad
        spacing: 8

        Text { renderType: Text.NativeRendering; font.family: "Segoe UI"; 
            visible: root.title !== ""
            width: parent.width
            text: root.title
            color: root.th ? root.th.c("Foreground") : "#1A1A1E"
            font.pixelSize: root.th ? root.th.design("TypeBase") : 16
            font.weight: root.th ? root.th.design("WeightMedium") : Font.Medium
            lineHeight: root.th ? root.th.n("card","TitleLineHeight") / root.th.design("TypeBase") : 1.4
            lineHeightMode: Text.FixedHeight
        }
        Text { renderType: Text.NativeRendering; font.family: "Segoe UI"; 
            visible: root.description !== ""
            width: parent.width
            text: root.description
            color: root.th ? root.th.c("TextSecondary") : "#5A5A62"
            font.pixelSize: root.th ? root.th.design("TypeSM") : 13
            wrapMode: Text.WordWrap
        }

        Column {
            id: _body
            width: parent.width
            spacing: root.th ? root.th.n("card","FooterGap") : 8
        }

        Column {
            id: _footer
            visible: root.showFooter
            width: parent.width
            spacing: 8
            topPadding: root.th ? root.th.t4(root.th.n("card","FooterMargin"), 1) : 12
        }
    }
}
