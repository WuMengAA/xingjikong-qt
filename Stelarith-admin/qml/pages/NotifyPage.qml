import QtQuick
import QtQuick.Layouts
import QtShadcn

// ③ 通知 / 岛：广播通知、定时通知、岛面板。以被控端已有 action 为准。
Item {
    id: root

    QtShadcnTheme { id: theme }

    property string notifyTitle: ""
    property string notifyContent: ""

    function target() {
        return { uid: bridge.selectedUid, schoolId: "", classId: "" }
    }

    function sendNotify() {
        const t = target()
        const params = {
            title: root.notifyTitle,
            content: root.notifyContent,
            kind: "banner",
            severity: ""
        }
        bridge.sendInstruction("notify", params, t.uid, t.schoolId, t.classId)
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: theme.spacingLg
        spacing: theme.spacingLg

        SectionCard {
            title: "广播通知"
            description: "走被控端 notify action；标题与正文由 C++ 组装 params，QML 不解析回执。"

            Column {
                width: parent.width
                spacing: theme.spacingSm

                ShadcnInput {
                    id: titleInput
                    width: parent.width
                    placeholderText: "通知标题（24 字内）"
                    onTextEdited: root.notifyTitle = text
                }
                ShadcnInput {
                    id: contentInput
                    width: parent.width
                    placeholderText: "通知正文（64 字内）"
                    onTextEdited: root.notifyContent = text
                }
                Row {
                    spacing: theme.spacingSm
                    ShadcnButton {
                        text: "发送通知"
                        iconName: "send"
                        onClicked: root.sendNotify()
                    }
                    ShadcnButton {
                        text: "清空"
                        variant: ShadcnButton.Variant.Ghost
                        onClicked: {
                            titleInput.text = ""
                            contentInput.text = ""
                            root.notifyTitle = ""
                            root.notifyContent = ""
                        }
                    }
                }
            }
        }

        SectionCard {
            title: "定时与计划通知"
            description: "被控端已实现 schedule_notify / schedule_alarm / cancel_notify / cancel_schedule。"

            ActionGrid {
                width: parent.width
                actions: [
                    { action: "list_notifies",   label: "通知列表",   icon: "list" },
                    { action: "list_schedules",  label: "计划列表",   icon: "calendar" },
                    { action: "list_alarms",     label: "提醒列表",   icon: "bell" },
                    { action: "cancel_notify",   label: "清除通知",   icon: "x", danger: true },
                    { action: "cancel_schedule", label: "取消计划",   icon: "x", danger: true },
                    { action: "cancel_alarm",    label: "取消提醒",   icon: "x", danger: true }
                ]
                onActionClicked: (action) => {
                    const t = root.target()
                    bridge.sendInstruction(action, {}, t.uid, t.schoolId, t.classId)
                }
            }
        }

        SectionCard {
            title: "灵动岛"
            description: "island_panel / island_panel_close 控制岛面；本页只下发开关，不重绘岛本身。"

            Row {
                spacing: theme.spacingSm
                ShadcnButton {
                    text: "打开岛面板"
                    iconName: "layout-grid"
                    onClicked: {
                        const t = root.target()
                        bridge.sendInstruction("island_panel", {}, t.uid, t.schoolId, t.classId)
                    }
                }
                ShadcnButton {
                    text: "收起岛面板"
                    variant: ShadcnButton.Variant.Outline
                    iconName: "x"
                    onClicked: {
                        const t = root.target()
                        bridge.sendInstruction("island_panel_close", {}, t.uid, t.schoolId, t.classId)
                    }
                }
            }
        }
    }
}
