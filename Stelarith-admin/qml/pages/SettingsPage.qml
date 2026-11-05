import QtQuick
import QtQuick.Layouts
import QtShadcn

// ⑥ 设置：连接参数（隔离实例验收用）+ 主题 + 更新日志。
// 全局主题走 QtShadcn 单例 ThemeManager.mode。
//
// Flickable 是必需的：四张卡在 1280×800 内容区（扣 56 顶栏与 48 边距）放不下，
// 用 ColumnLayout 直接 anchors.fill 会把「错误信息」卡压出窗口且无法滚动。
Item {
    id: root

    QtShadcnTheme { id: theme }

    property string urlDraft: bridge.serverUrl
    property string tokenDraft: bridge.adminToken

    Flickable {
        anchors.fill: parent
        contentWidth: width
        contentHeight: col.implicitHeight + theme.spacingLg * 2
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        ColumnLayout {
            id: col
            x: theme.spacingLg
            y: theme.spacingLg
            // Flickable 的 contentItem 宽 = contentWidth = 视口宽 ⇒ 减两侧边距即内容宽。
            width: parent.width - theme.spacingLg * 2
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

            // 更新日志：数据源与现役 GET /api/public/ota 同一份 ota-*.json（不另造真源）。
            // 内容全部由 C++ 解析成扁平属性，QML 不解析原始 JSON（§10.9）。
            SectionCard {
                title: "更新日志"
                description: "与现役云端同一份 OTA 清单（Stelarith-cloud/ota-*.json）。"

                Column {
                    width: parent.width
                    spacing: theme.spacingSm

                    Row {
                        spacing: theme.spacingSm

                        ShadcnBadge {
                            text: bridge.changelogVersion !== "" ? bridge.changelogVersion : "暂无"
                            variant: ShadcnBadge.Variant.Secondary
                            anchors.verticalCenter: parent.verticalCenter
                        }
                        ShadcnLabel {
                            text: bridge.changelogPublishedAt
                            variant: ShadcnLabel.Variant.Muted
                            size: ShadcnLabel.Size.Small
                            anchors.verticalCenter: parent.verticalCenter
                        }
                        ShadcnButton {
                            text: "刷新"
                            variant: ShadcnButton.Variant.Ghost
                            iconName: "refresh-cw"
                            onClicked: bridge.refreshChangelog()
                        }
                    }

                    // notes 由云端写成带真换行的多行文本（alpha 档当前 9 行）⇒ 直接 WordWrap 渲染。
                    ShadcnLabel {
                        text: bridge.changelogNotes !== "" ? bridge.changelogNotes : "尚无更新说明。"
                        variant: ShadcnLabel.Variant.Muted
                        size: ShadcnLabel.Size.Small
                        wrapMode: Text.WordWrap
                        width: parent.width
                        visible: bridge.changelogNotes !== ""
                    }
                    ShadcnLabel {
                        text: "尚无更新说明。"
                        variant: ShadcnLabel.Variant.Muted
                        size: ShadcnLabel.Size.Small
                        visible: bridge.changelogNotes === ""
                    }

                    ShadcnLabel {
                        text: "已发布 " + bridge.changelogCount + " 个版本"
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
}
