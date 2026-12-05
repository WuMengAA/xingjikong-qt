// arc:Alert —— 委托 ShadcnAlert；档位口径对齐 examples/showcase/pages/AlertPage.qml。
// 保留旧 tone API（info|success|warning|danger）、title/description/isOpen/dismissible，
// 既有页面零改动；底色/描边/图标全部来自 QtShadcn token。
import QtQuick
import QtShadcn

Item {
    id: root

    property var th: null
    property string tone: "info"        // info | success | warning | danger
    property string title: ""
    property string description: ""
    property bool isOpen: true
    property bool dismissible: false
    signal dismissed()

    visible: isOpen

    readonly property int _variant: tone === "success" ? ShadcnAlert.Variant.Success
        : tone === "warning" ? ShadcnAlert.Variant.Warning
        : tone === "danger" ? ShadcnAlert.Variant.Destructive
        : ShadcnAlert.Variant.Default

    implicitWidth: 360
    height: _alert.implicitHeight

    ShadcnAlert {
        id: _alert
        width: root.width
        title: root.title
        description: root.description
        variant: root._variant

        // dismissible：action slot 里一个 ghost 关闭按钮（由 ShadcnAlert 排到右侧）
        ShadcnButton {
            visible: root.dismissible
            text: "×"
            variant: ShadcnButton.Variant.Ghost
            size: ShadcnButton.Size.Small
            onClicked: root.dismissed()
        }
    }
}
