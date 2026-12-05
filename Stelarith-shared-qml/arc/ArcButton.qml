// arc:Button —— 只做旧字符串 API → ShadcnButton 的纯转发。
// 样式、档位、状态全部由库本体绘制，本文件不覆盖颜色/圆角/字号/间距，
// 变体与尺寸口径对齐 examples/showcase/pages/ButtonPage.qml：
//   variant  primary | secondary | outline | ghost | destructive | text(Link)
//   size     xs | sm | md | lg | icon
// 状态     busy(loading) / disabled / checkable(checked)
import QtQuick
import QtShadcn

Item {
    id: root

    property var th: null
    property string text: ""
    property string icon: ""
    property string variant: "primary"
    property string size: "md"
    property bool busy: false
    property bool checkable: false
    property bool checked: false
    signal clicked()

    readonly property int _variant: variant === "secondary" ? ShadcnButton.Variant.Secondary
        : variant === "outline" ? ShadcnButton.Variant.Outline
        : variant === "ghost" ? ShadcnButton.Variant.Ghost
        : variant === "destructive" ? ShadcnButton.Variant.Destructive
        : variant === "text" || variant === "link" ? ShadcnButton.Variant.Link
        : ShadcnButton.Variant.Primary
    readonly property int _size: size === "xs" ? ShadcnButton.Size.ExtraSmall
        : size === "sm" ? ShadcnButton.Size.Small
        : size === "icon" ? ShadcnButton.Size.Icon
        : size === "lg" ? ShadcnButton.Size.Large
        : ShadcnButton.Size.Medium

    onCheckedChanged: if (_btn.checkable && _btn.checked !== checked) _btn.checked = checked

    implicitWidth: _btn.implicitWidth
    implicitHeight: _btn.implicitHeight
    width: implicitWidth
    height: implicitHeight

    ShadcnButton {
        id: _btn
        width: parent.width
        height: parent.height
        text: root.text
        iconName: root.icon !== "" ? root._iconName(root.icon) : ""
        variant: root._variant
        size: root._size
        loading: root.busy
        enabled: root.enabled
        checkable: root.checkable
        checked: root.checked
        onCheckedChanged: if (root.checkable && root.checked !== checked) root.checked = checked
        onClicked: root.clicked()
    }

    // 已是 lucide 名（含连字符或全小写）直接透传；ArcIcon 的 PascalCase kind 按
    // lucide 命名规则转 kebab：Check→check、RefreshCw→refresh-cw、Trash2→trash-2。
    function _iconName(k) {
        if (k.indexOf("-") >= 0 || k === k.toLowerCase()) return k
        return k.replace(/([a-z0-9])([A-Z])/g, "$1-$2")
            .replace(/([a-zA-Z])([0-9])/g, "$1-$2")
            .toLowerCase()
    }
}
