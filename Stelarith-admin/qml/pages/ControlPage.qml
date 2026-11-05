import QtQuick
import QtQuick.Layouts
import QtShadcn

// ② 控制：以被控端已有 action 为准（execute_action.cpp 的 69 个），先跑通高频 15 个。
// QML 只画图 + 发信号；下发由 bridge.sendInstruction 落 C++（§10.9）。
Item {
    id: root

    signal actionDone(string action, string id)

    QtShadcnTheme { id: theme }

    readonly property var coreActions: [
        { action: "ping",            label: "连通测试",   icon: "wifi" },
        { action: "screenshot",      label: "截图",       icon: "image" },
        { action: "lock",            label: "锁定桌面",   icon: "lock" },
        { action: "shutdown",        label: "远程关机",   icon: "x", danger: true },
        { action: "reboot",          label: "远程重启",   icon: "refresh-cw", danger: true },
        { action: "set_volume",      label: "音量设置",   icon: "sliders" },
        { action: "process_list",    label: "进程列表",   icon: "list" },
        { action: "time_status",     label: "时间状态",   icon: "clock" },
        { action: "notify",          label: "广播通知",   icon: "bell" },
        { action: "study_mode_start",label: "进入学习模式", icon: "book" },
        { action: "study_mode_stop", label: "退出学习模式", icon: "book" },
        { action: "soft_freeze",     label: "冻结屏幕",   icon: "eye-off" },
        { action: "soft_unfreeze",   label: "解除冻结",   icon: "eye" },
        { action: "soft_policy_get", label: "读取策略",   icon: "sliders" },
        { action: "play_schedule_get", label: "读取作息", icon: "calendar" }
    ]

    function currentTarget() {
        return {
            uid: bridge.selectedUid,
            schoolId: "",
            classId: ""
        }
    }

    function dispatch(action) {
        const t = currentTarget()
        const id = bridge.sendInstruction(action, {}, t.uid, t.schoolId, t.classId)
        if (id !== "")
            root.actionDone(action, id)
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: theme.spacingLg
        spacing: theme.spacingLg

        SectionCard {
            title: "目标"
            description: "在「设备 / 总览」页选中一台设备即为定向目标；不选则按班下发。"

            RowLayout {
                width: parent.width
                spacing: theme.spacingSm
                ShadcnLabel {
                    text: bridge.selectedUid !== ""
                        ? "定向设备：" + bridge.selectedUid
                        : "未选中设备（指令将按班下发）"
                    Layout.fillWidth: true
                }
                ShadcnBadge {
                    text: bridge.connected ? "已连接" : "未连接"
                    variant: bridge.connected
                        ? ShadcnBadge.Variant.Default
                        : ShadcnBadge.Variant.Destructive
                }
            }
        }

        SectionCard {
            title: "常用指令"
            description: "点击即下发；回执在总览页事件流水中按 id 配对。"

            ActionGrid {
                width: parent.width
                actions: root.coreActions
                onActionClicked: (action) => root.dispatch(action)
            }
        }

        SectionCard {
            title: "说明"
            description: "本页只覆盖被控端已实现且稳定的高频指令。终端 / 批注 / 文件分发等"
                + "高阶能力按裁决放在二级面板或占位，待逐项对齐协议后再补。"

            ShadcnLabel {
                text: "下发路径：QML → bridge.sendInstruction → /ws/admin instruction"
                    + " → 后端 MessageRouter → /ws/agent instruction → 被控端 executeAction。"
                variant: ShadcnLabel.Variant.Muted
                size: ShadcnLabel.Size.Small
                wrapMode: Text.WordWrap
                width: parent.width
            }
        }
    }
}
