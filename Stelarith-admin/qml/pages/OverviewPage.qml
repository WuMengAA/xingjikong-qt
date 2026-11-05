import QtQuick
import QtQuick.Layouts
import QtShadcn

// ① 设备 / 总览：统计 + 设备清单 + 事件流水。
// 数据全部来自 C++ 强类型模型（DeviceModel / EventLogModel），QML 只 bind，不解析 JSON。
Item {
    id: root

    QtShadcnTheme { id: theme }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: theme.spacingLg
        spacing: theme.spacingLg

        // ── 统计行 ─────────────────────────────────────────────
        RowLayout {
            Layout.fillWidth: true
            spacing: theme.spacingMd
            StatCard {
                label: "全部设备"
                value: bridge.deviceCount.toString()
                hint: "后端设备表条目"
                dotStatus: ShadcnStatusDot.Status.None
            }
            StatCard {
                label: "在线设备"
                value: bridge.onlineCount.toString()
                hint: "来自连接网关实时注册表"
                dotStatus: ShadcnStatusDot.Status.Online
            }
            StatCard {
                label: "离线设备"
                value: (bridge.deviceCount - bridge.onlineCount).toString()
                hint: "含未注册与心跳超时"
                dotStatus: ShadcnStatusDot.Status.Offline
            }
            StatCard {
                label: "连接状态"
                value: bridge.connected ? "已连接" : "未连接"
                hint: bridge.statusText
                dotStatus: bridge.connected
                    ? ShadcnStatusDot.Status.Online
                    : ShadcnStatusDot.Status.Danger
            }
        }

        // ── 设备清单 ───────────────────────────────────────────
        SectionCard {
            title: "设备清单"
            description: "点击一行选中该设备；控制 / 通知 / 媒体页的定向指令以选中项为目标。"

            Column {
                width: parent.width
                spacing: theme.spacingSm

                ShadcnButton {
                    text: "刷新设备表"
                    iconName: "refresh-cw"
                    variant: ShadcnButton.Variant.Outline
                    onClicked: bridge.refreshDevices()
                }

                ListView {
                    id: devList
                    width: parent.width
                    height: 168
                    clip: true
                    model: bridge.devices
                    boundsBehavior: Flickable.StopAtBounds

                    delegate: Rectangle {
                        required property var model
                        width: devList.width
                        height: 40
                        radius: theme.radius
                        color: bridge.selectedUid === model.uid
                            ? Qt.rgba(theme.primary.r, theme.primary.g, theme.primary.b, 0.10)
                            : "transparent"

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: theme.spacingMd
                            anchors.rightMargin: theme.spacingMd
                            spacing: theme.spacingSm

                            ShadcnStatusDot {
                                status: model.online
                                    ? ShadcnStatusDot.Status.Online
                                    : ShadcnStatusDot.Status.Offline
                                size: 8
                                Layout.alignment: Qt.AlignVCenter
                            }
                            ShadcnLabel {
                                text: model.name || model.uid
                                Layout.fillWidth: true
                                Layout.alignment: Qt.AlignVCenter
                            }
                            ShadcnBadge {
                                text: model.online ? "在线" : "离线"
                                variant: model.online
                                    ? ShadcnBadge.Variant.Default
                                    : ShadcnBadge.Variant.Secondary
                            }
                            ShadcnLabel {
                                text: model.version
                                variant: ShadcnLabel.Variant.Muted
                                size: ShadcnLabel.Size.Small
                                Layout.alignment: Qt.AlignVCenter
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: bridge.selectDevice(model.uid)
                        }
                    }

                    Text {
                        anchors.centerIn: parent
                        visible: devList.count === 0
                        text: "还没有设备。启动后端并让被控端连上后点「刷新设备表」。"
                        color: theme.mutedForeground
                        font.pixelSize: 13
                    }
                }
            }
        }

        // ── 事件流水 ───────────────────────────────────────────
        SectionCard {
            title: "事件流水"
            description: "最近 200 条：连接、鉴权、指令下发、上行状态。"

            ListView {
                width: parent.width
                height: 120
                clip: true
                model: bridge.logs
                boundsBehavior: Flickable.StopAtBounds

                delegate: RowLayout {
                    required property var model
                    width: parent ? parent.width : 0
                    spacing: theme.spacingSm
                    Text {
                        text: model.time
                        color: theme.mutedForeground
                        font.pixelSize: 12
                        font.family: "Consolas"
                    }
                    Text {
                        text: model.level.toUpperCase()
                        color: model.level === "error" ? theme.destructive
                             : model.level === "warn" ? theme.warning
                             : theme.success
                        font.pixelSize: 12
                        font.family: "Consolas"
                    }
                    Text {
                        text: model.source + " · " + model.text
                        color: theme.foreground
                        font.pixelSize: 12
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                    }
                }
            }
        }
    }
}
