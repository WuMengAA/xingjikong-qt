import QtQuick
import QtQuick.Layouts
import QtShadcn

// ⑤ 计划 / 自动化：被控端本地计划（play_schedule_* / schedule_* / automation_*）
// 与后端调度引擎（REST /api/automations，五模块之④）共用一页入口。
// 本轮先跑通「指令可下发 + 状态可读」；后端规则表的 CRUD 按裁决放二级面板，
// 不臆造交互（用户 m07138：模糊和未知的 UI 必须问）。
Item {
    id: root

    QtShadcnTheme { id: theme }

    function target() {
        return { uid: bridge.selectedUid, schoolId: "", classId: "" }
    }

    function dispatch(action) {
        const t = target()
        bridge.sendInstruction(action, {}, t.uid, t.schoolId, t.classId)
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: theme.spacingLg
        spacing: theme.spacingLg

        SectionCard {
            title: "作息与本地计划"
            description: "被控端 play_schedule_get / set；schedule_alarm / notify / reboot / shutdown。"

            ActionGrid {
                width: parent.width
                actions: [
                    { action: "play_schedule_get", label: "读取作息", icon: "calendar" },
                    { action: "list_schedules",    label: "计划列表", icon: "list" },
                    { action: "list_alarms",       label: "提醒列表", icon: "bell" },
                    { action: "cancel_schedule",   label: "取消计划", icon: "x", danger: true }
                ]
                onActionClicked: (action) => root.dispatch(action)
            }
        }

        SectionCard {
            title: "本地自动化"
            description: "被控端 automation_list / run / toggle / upsert / remove。"

            ActionGrid {
                width: parent.width
                actions: [
                    { action: "automation_list",   label: "规则列表", icon: "list" },
                    { action: "automation_run",    label: "立即执行", icon: "play" },
                    { action: "automation_toggle", label: "启停规则", icon: "sliders" },
                    { action: "automation_remove", label: "删除规则", icon: "trash-2", danger: true }
                ]
                onActionClicked: (action) => root.dispatch(action)
            }
        }

        SectionCard {
            title: "后端调度引擎"
            description: "新后端 /api/automations 已落地 cron + 条件触发，规则带"
                + " (school_id, class_id) 隔离。规则表的新建 / 编辑面板待点单，"
                + "本页不臆造表单字段与交互。"

            ShadcnLabel {
                text: "已有接口：GET /api/automations · POST /api/automations"
                    + " · GET /api/events（审计流水）。"
                variant: ShadcnLabel.Variant.Muted
                size: ShadcnLabel.Size.Small
                wrapMode: Text.WordWrap
                width: parent.width
            }
        }
    }
}
