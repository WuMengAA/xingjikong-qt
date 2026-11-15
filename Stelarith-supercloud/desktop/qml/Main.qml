// 桌面控制台外壳。只做三件事：拿主题、摆侧栏+顶栏、按 key 切页面。
// 全部视觉零件来自 arc/（TKCode.Arc 的 Qt/QML 移植层），本文件不写任何颜色与字号。
import QtQuick 2.15
import QtQuick.Window 2.15
import "arc" as Arc
import "pages" as Pages

Window {
    id: app
    visible: true
    width: 1280; height: 860
    minimumWidth: 1024; minimumHeight: 700
    title: "星集控 · 超级云端"
    color: theme.c("Background")

    // 深色起手：这个窗口常挂在运维副屏上，浅色底反光刺眼（与网页控制台同一取舍）
    property bool startDark: true
    property int startAccent: 2
    property string section: "overview"
    property bool collapsed: false

    readonly property var snapshot: Backend

    Arc.ArcTheme { id: theme; dark: app.startDark; accentIndex: app.startAccent }

    // 侧栏分组按"运维一天的动作顺序"：先看状态 → 再装机 → 出问题去体检
    readonly property var navSections: [
        { header: "", items: [
            { key: "overview", label: "总览", icon: "LayoutDashboard" },
            { key: "setup", label: "初始化", icon: "CircleCheck" }
        ] },
        { header: "接入", items: [
            { key: "enroll", label: "接入设备", icon: "Users" }
        ] },
        { header: "维护", items: [
            { key: "doctor", label: "体检", icon: "ListChecks" },
            { key: "logs", label: "日志", icon: "ScrollText" }
        ] },
        { header: "配置", items: [
            { key: "network", label: "网络与域名", icon: "Settings" },
            { key: "tokens", label: "令牌", icon: "KeyRound" },
            { key: "backup", label: "备份", icon: "Database" }
        ] },
        { header: "完整后台", items: [
            { key: "arc", label: "arc 后台", icon: "Layers" }
        ] }
    ]

    function titleFor(k) {
        if (k === "overview") return "总览"
        if (k === "setup") return "初始化"
        if (k === "enroll") return "接入设备"
        if (k === "doctor") return "体检"
        if (k === "logs") return "日志"
        if (k === "network") return "网络与域名"
        if (k === "tokens") return "令牌"
        if (k === "backup") return "备份"
        if (k === "arc") return "arc 完整后台"
        return ""
    }

    Arc.Sidebar {
        id: side
        visible: app.section !== "arc"
        height: parent.height
        th: theme
        collapsed: app.collapsed
        sections: app.navSections
        currentKey: app.section
        workspaceName: ((Backend.site && Backend.site.name) || "") !== "" ? Backend.site.name : "超级云端"
        accountName: (Backend.version || "") !== "" ? ("v" + Backend.version) : "未连接"
        accountRole: (Backend.cloud && Backend.cloud.running === true) ? "运行中" : "未运行"
        onNavigate: function (k) { app.section = k }
        onToggleCollapse: app.collapsed = !app.collapsed
    }

    Item {
        id: shellHost
        visible: app.section !== "arc"
        x: side.width
        width: parent.width - side.width
        height: parent.height

        Arc.ArcTopBar {
            id: topbar
            width: parent.width
            th: theme
            title: app.titleFor(app.section)
            collapsed: app.collapsed
            onToggleSidebar: app.collapsed = !app.collapsed
            onCycleTheme: app.startDark = !app.startDark
        }

        Shell {
            id: body
            anchors.top: topbar.bottom
            width: parent.width
            height: parent.height - topbar.height
            th: theme
            section: app.section
            onNavigate: function (k) { app.section = k }
        }
    }

    // README §0.2 A)：完整 ArcAdminApp 独占整个窗口（它自带侧栏/顶栏，
    // 不能与自绘壳并存，否则双栏）。只有在 section === "arc" 才实例化。
    Loader {
        width: app.width
        height: app.height
        active: app.section === "arc"
        sourceComponent: Pages.ArcConsoleView {
            onNavigate: function (k) { app.section = k }
        }
    }
}
