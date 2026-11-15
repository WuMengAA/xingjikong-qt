// 体检页：分级显示。error 卡服务、warn 是"能跑但会疼"。
// 把 warn 也画成红的，第一天就会训练用户忽略红色 —— 那时真 error 也没人看。
import QtQuick 2.15
import "../arc" as Arc

Item {
    id: root
    property var th: null
    signal navigate(string key)

    readonly property var checks: Backend.doctor.checks || []

    Column {
        x: 28; y: 20
        width: root.width - 56
        spacing: 14

        Arc.ArcPageHeader {
            th: root.th
            title: "体检"
            subtitle: "把「为什么起不来」变成一张能照着改的清单"
        }

        Row {
            spacing: 10
            Arc.ArcBadge {
                th: root.th
                text: (Backend.doctor.errors || 0) === 0 ? "通过" : ((Backend.doctor.errors || 0) + " 项错误")
                tone: (Backend.doctor.errors || 0) === 0 ? "success" : "danger"
            }
            Arc.ArcBadge {
                th: root.th
                visible: (Backend.doctor.warnings || 0) > 0
                text: (Backend.doctor.warnings || 0) + " 条提醒"
                tone: "warning"
            }
            Arc.ArcButton {
                th: root.th; text: Backend.busy ? "体检中…" : "重新体检"
                variant: "secondary"; size: "sm"
                enabled: !Backend.busy
                onClicked: Backend.refresh()
            }
        }

        Arc.ArcCard {
            width: parent.width
            th: root.th
            title: "检查项"

            Column {
                width: parent.width
                spacing: 0
                Repeater {
                    model: root.checks
                    delegate: Rectangle {
                        required property var modelData
                        width: parent.width
                        height: _col.implicitHeight + 20
                        color: "transparent"
                        Rectangle {
                            anchors.bottom: parent.bottom
                            width: parent.width; height: 1
                            color: root.th.c("BorderSubtle")
                        }
                        Row {
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width
                            spacing: 12
                            Rectangle {
                                width: 22; height: 22; radius: 11
                                anchors.verticalCenter: parent.verticalCenter
                                color: modelData.level === "error" ? root.th.c("Danger")
                                     : modelData.level === "warn" ? root.th.c("Warning")
                                     : root.th.c("Success")
                                Text {
                                    anchors.centerIn: parent
                                    text: modelData.level === "info" ? "✓" : (modelData.level === "error" ? "!" : "·")
                                    color: root.th.c("Background")
                                    font.pixelSize: 11
                                    font.family: "Microsoft YaHei"
                                }
                            }
                            Column {
                                id: _col
                                width: parent.width - 40
                                spacing: 2
                                Row {
                                    spacing: 8
                                    Text {
                                        renderType: Text.NativeRendering; font.family: "Microsoft YaHei"
                                        text: modelData.name
                                        color: root.th.c("Foreground")
                                        font.pixelSize: root.th.design("TypeBase")
                                    }
                                    Text {
                                        renderType: Text.NativeRendering; font.family: "Microsoft YaHei"
                                        text: modelData.level === "error" ? "错误"
                                            : modelData.level === "warn" ? "提醒" : "正常"
                                        color: modelData.level === "error" ? root.th.c("Danger")
                                             : modelData.level === "warn" ? root.th.c("Warning")
                                             : root.th.c("Success")
                                        font.pixelSize: root.th.design("TypeSM")
                                    }
                                }
                                Text {
                                    renderType: Text.NativeRendering; font.family: "Microsoft YaHei"
                                    width: parent.width; wrapMode: Text.Wrap
                                    text: modelData.detail
                                    color: root.th.c("TextSecondary")
                                    font.pixelSize: root.th.design("TypeSM")
                                }
                                Text {
                                    renderType: Text.NativeRendering; font.family: "Microsoft YaHei"
                                    width: parent.width; wrapMode: Text.Wrap
                                    visible: !modelData.ok && modelData.fix !== ""
                                    text: "怎么改：" + modelData.fix
                                    color: root.th.c("Warning")
                                    font.pixelSize: root.th.design("TypeSM")
                                }
                            }
                        }
                    }
                }
            }
        }

        Arc.ArcCard {
            width: parent.width
            th: root.th
            title: "诊断信息"
            description: "窗口里看不到控制台输出时，把这几行贴进工单。"
            Text {
                renderType: Text.NativeRendering; font.family: "Microsoft YaHei"
                width: parent.width
                wrapMode: Text.WrapAnywhere
                text: Backend.diagnose()
                color: root.th.c("TextSecondary")
                font.pixelSize: root.th.design("TypeSM")
            }
        }
    }
}
