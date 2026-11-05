import QtQuick
import QtQuick.Layouts
import QtShadcn

// ④ 媒体 / 课件：被控端已实现 media_* / ppt_* / file_push / remote_control_*。
Item {
    id: root

    QtShadcnTheme { id: theme }

    function target() {
        return { uid: bridge.selectedUid, schoolId: "", classId: "" }
    }

    function dispatch(action, params) {
        const t = target()
        bridge.sendInstruction(action, params || {}, t.uid, t.schoolId, t.classId)
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: theme.spacingLg
        spacing: theme.spacingLg

        SectionCard {
            title: "课件控制"
            description: "ppt_app / ppt_goto / ppt_next / ppt_prev / ppt_status。"

            ActionGrid {
                width: parent.width
                actions: [
                    { action: "ppt_status", label: "课件状态", icon: "info" },
                    { action: "ppt_next",   label: "下一页",   icon: "chevron-right" },
                    { action: "ppt_prev",   label: "上一页",   icon: "chevron-left" },
                    { action: "ppt_app",    label: "打开课件", icon: "file" }
                ]
                onActionClicked: (action) => root.dispatch(action)
            }
        }

        SectionCard {
            title: "媒体与会话"
            description: "media_list / media_session_start / media_session_stop / media_delete。"

            ActionGrid {
                width: parent.width
                actions: [
                    { action: "media_list",          label: "媒体清单",   icon: "list" },
                    { action: "media_session_start", label: "开始会话",   icon: "play" },
                    { action: "media_session_stop",  label: "结束会话",   icon: "pause" },
                    { action: "media_delete",        label: "删除媒体",   icon: "trash-2", danger: true }
                ]
                onActionClicked: (action) => root.dispatch(action)
            }
        }

        SectionCard {
            title: "屏幕与远控"
            description: "remote_control_start / stop 走二进制帧链路；本页只发启停指令。"

            Row {
                spacing: theme.spacingSm
                ShadcnButton {
                    text: "开始远程控制"
                    iconName: "monitor"
                    onClicked: {
                        const t = root.target()
                        bridge.selectDevice(t.uid)
                        root.dispatch("remote_control_start")
                    }
                }
                ShadcnButton {
                    text: "停止远程控制"
                    variant: ShadcnButton.Variant.Outline
                    iconName: "x"
                    onClicked: root.dispatch("remote_control_stop")
                }
            }
        }

        SectionCard {
            title: "文件分发（占位）"
            description: "file_push / file_chunk / file_done 已实现，但需要选择本地文件与分片，"
                + "按裁决放在二级面板，本页不臆造交互。"

            ShadcnLabel {
                text: "待点单：文件选择方式、分片大小、断点续传策略。"
                variant: ShadcnLabel.Variant.Muted
                size: ShadcnLabel.Size.Small
            }
        }
    }
}
