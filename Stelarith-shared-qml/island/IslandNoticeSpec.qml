import QtQuick 2.15

// 通知统一语义层（2026-12-19）：档位标签/图标、强调色、浅底、深浅反差一次定义。
// 收起通知卡、居中卡、全屏公告、抽奖卡、入场动效、铃铛角标都经 theme.notice 取用，
// 组件不再各写 if/else；旧别名（warn/alert/reminder/error…）在这里一次性归一。
QtObject {
    id: spec
    property var theme: null

    readonly property var styles: ({
        "urgent": { label: "紧急", icon: "triangle-alert" },
        "inform": { label: "警告", icon: "info" },
        "remind": { label: "提醒", icon: "bell" },
        "notice": { label: "通知", icon: "bell" },
        "":       { label: "通知", icon: "bell" }
    })
    readonly property real barH: 3
    readonly property real chipRadius: 999

    function canonical(s) {
        var v = String(s || "").trim().toLowerCase()
        if (v === "urgent" || v === "emergency" || v === "error" || v === "danger") return "urgent"
        if (v === "inform" || v === "warning" || v === "warn" || v === "alert") return "inform"
        if (v === "remind" || v === "reminder") return "remind"
        return "notice"
    }
    function style(s) {
        var k = canonical(s)
        return styles[k] || styles[""]
    }
    function accent(s) {
        var k = canonical(s)
        if (k === "urgent") return theme ? theme.severityColor("urgent") : "#B3261E"
        if (k === "inform") return theme ? theme.severityColor("inform") : "#C88C0A"
        if (k === "remind") return theme ? theme.severityColor("remind") : "#148C3C"
        return theme ? theme.accent : "#4F9DFF"
    }
    function soft(s, base) {
        var c = (base !== undefined && base !== null) ? base : accent(s)
        return Qt.rgba(c.r, c.g, c.b, (theme && theme.light) ? 0.10 : 0.16)
    }
    // 深色底上的文字反差：浅色主题不换底；severity 非空时底色是深色强调色，必须用白字。
    function ink(s) {
        return (!theme || !theme.light || String(s || "") !== "") ? "#FFFFFF" : "#0A0A0A"
    }
    function inkSub(s) {
        return (!theme || !theme.light || String(s || "") !== "")
            ? Qt.rgba(1, 1, 1, 0.86) : "#3A3A3A"
    }
}