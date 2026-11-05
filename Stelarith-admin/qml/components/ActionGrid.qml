import QtQuick
import QtQuick.Layouts
import QtShadcn

// 动作网格：把「指令名 + 显示文案 + 图标」的列表渲染成按钮阵列。
// 只发信号（actionClicked），真正下发由各页调 bridge.sendInstruction —— QML 不碰网络。
Item {
    id: root

    // 每项：{ action, label, icon, variant, danger }
    property var actions: []
    signal actionClicked(string action, string label)

    implicitHeight: grid.implicitHeight
    implicitWidth: 320

    QtShadcnTheme { id: theme }

    GridLayout {
        id: grid
        width: parent.width
        columns: Math.max(1, Math.floor(width / 168))
        rowSpacing: theme.spacingSm
        columnSpacing: theme.spacingSm

        Repeater {
            model: root.actions
            delegate: ShadcnButton {
                required property var modelData
                Layout.fillWidth: true
                Layout.preferredHeight: 40
                text: modelData.label || ""
                iconName: modelData.icon || ""
                variant: modelData.danger
                    ? ShadcnButton.Variant.Destructive
                    : (modelData.variant !== undefined
                        ? modelData.variant
                        : ShadcnButton.Variant.Secondary)
                onClicked: root.actionClicked(modelData.action || "", modelData.label || "")
            }
        }
    }
}
