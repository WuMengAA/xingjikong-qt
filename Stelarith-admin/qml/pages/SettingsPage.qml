import QtQuick
import QtQuick.Layouts
import QtShadcn

// ⑥ 设置：连接参数（隔离实例验收用）+ 主题。全局主题走 QtShadcn 单例 ThemeManager.mode。
Item {
    id: root

    QtShadcnTheme { id: theme }

    property string urlDraft: bridge.serverUrl
    property string tokenDraft: bridge.adminToken

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: theme.spacingLg
        spacing: theme.spacingLg

        SectionCard {
            title: "连接"
            description: "默认 ws://127.0.0.1:8855/ws/admin（隔离实例，不碰生产 8788）。"

            Column {
                width: parent.width
                spacing: theme.spacingSm

                ShadcnLabel { text: "后端 WebSocket 地址"; size: ShadcnLabel.Size.Small }
                ShadcnInput {
                    width: parent.width
                    text: root.urlDraft
                    placeholderText: "ws://127.0.0.1:8855/ws/admin"
                    onTextEdited: root.urlDraft = text
                }
                ShadcnLabel { text: "管理端令牌"; size: ShadcnLabel.Size.Small }
                ShadcnInput {
                    width: parent.width
                    text: root.tokenDraft
                    echoMode: TextInput.Password
                    placeholderText: "ADMIN_ADMIN_TOKEN"
                    onTextEdited: root.tokenDraft = text
                }
                Row {
                    spacing: theme.spacingSm
                    ShadcnButton {
                        text: "应用并重连"
                        iconName: "refresh-cw"
                        onClicked: {
                            // Q_PROPERTY 的 WRITE 方法只能在 QML 里用属性赋值触发，
                            // 不是 slot / Q_INVOKABLE，不能当函数调（bridge.setXxx 会报 not a function）。
                            bridge.serverUrl = root.urlDraft
                            bridge.adminToken = root.tokenDraft
                            bridge.disconnectFromServer()
                            bridge.connectToServer()
                        }
                    }
                    ShadcnButton {
                        text: "断开"
                        variant: ShadcnButton.Variant.Outline
                        iconName: "x"
                        onClicked: bridge.disconnectFromServer()
                    }
                    ShadcnButton {
                        text: "重新拉取"
                        variant: ShadcnButton.Variant.Ghost
                        iconName: "download"
                        onClicked: bridge.pollOnce()
                    }
                }
                ShadcnLabel {
                    text: bridge.statusText
                    variant: ShadcnLabel.Variant.Muted
                    size: ShadcnLabel.Size.Small
                }
            }
        }

        SectionCard {
            title: "外观"
            description: "浅色默认 + 可切深色（用户 m07543 裁决）。md3 已废弃，唯一设计语言 qtshadcn。"

            Row {
                spacing: theme.spacingMd
                ShadcnLabel { text: "深色模式"; anchors.verticalCenter: parent.verticalCenter }
                ShadcnSwitch {
                    checked: ThemeManager.mode === "dark"
                    onToggled: ThemeManager.mode = checked ? "dark" : "light"
                }
                ShadcnBadge {
                    text: ThemeManager.mode === "dark" ? "深色" : "浅色"
                    variant: ShadcnBadge.Variant.Secondary
                }
            }
        }

        SectionCard {
            title: "错误信息"
            description: "最近一次后端拒绝或连接异常。"

            ShadcnLabel {
                text: bridge.lastError !== "" ? bridge.lastError : "无"
                variant: bridge.lastError !== ""
                    ? ShadcnLabel.Variant.Destructive
                    : ShadcnLabel.Variant.Muted
                size: ShadcnLabel.Size.Small
                wrapMode: Text.WordWrap
                width: parent.width
            }
        }
    }
}
