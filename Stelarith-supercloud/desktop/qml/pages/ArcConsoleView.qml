// 按 arc/README.md §0.2 A) 的逐字接法，把 **完整后台应用 Arc.ArcAdminApp** 接进来。
//
// 之前只借了 Card/Button/Sidebar 这些零件自己拼外壳，没用它自带的
// Dashboard / Customers / Team / Billing / Settings 五个数据页与主题系统。
// 这一页补上：整个 ArcAdminApp 原样跑起来，四个数据源由 ArcData.js
// 从 Backend 的真读数翻译过来（不编营收、不编客户、不编发票）。
//
// 为什么它是独立视图而不是第 10 个业务页：ArcAdminApp 自带侧栏与顶栏，
// 塞进我们的内容区会出现双栏。切到这一页时 Main.qml 把自己的
// Sidebar/TopBar/Shell 全部隐藏，让 arc 独占整个窗口 —— 不是两套外壳并存。
//
// ★ 两个只有真跑才暴露的坑（本批逐页自检抓到）：
//   ① 属性不能叫 `data`：Item 基类有 default property list<Object> data，
//      覆盖它会让子项的 parent 解析成 null（报 "Cannot read property
//      'width' of null"）。改名 `arcData`。
//   ② 工具条不能用 `app.themeObj`：ArcAdminApp 在本文件**后面**才声明，
//      绑定初次求值时 app 尚未构造完。工具条自带一个 ArcTheme，
//      只把 dark / accentIndex 绑到 app 的公开属性上同步。
import QtQuick 2.15
import "../arc" as Arc
import "ArcData.js" as ArcData

Item {
    id: root
    signal navigate(string key)

    // var 换引用不发信号，绑定可能在注入前冻住（GoldenSignals 那次教训）。
    // 显式 rebuild + Connections，保证刷新按钮按下后数据真的跟上。
    property var arcData: null
    function rebuild() { root.arcData = ArcData.build(Backend) }
    Component.onCompleted: rebuild()
    Connections {
        target: Backend
        function onSnapshotChanged() { root.rebuild() }
    }

    Arc.ArcTheme {
        id: barTheme
        dark: app.startDark
        accentIndex: app.startAccent
    }

    // ── 工具条：返回 + 深浅 + 8 强调色（README §4 的主题能力全用上）──
    Rectangle {
        id: _bar
        width: root.width
        height: 40
        color: barTheme.c("Background")
        z: 2
        Rectangle {
            anchors.bottom: parent.bottom
            width: parent.width; height: 1
            color: barTheme.c("BorderSubtle")
        }
        Row {
            anchors.left: parent.left
            anchors.leftMargin: 14
            anchors.verticalCenter: parent.verticalCenter
            spacing: 10
            Arc.ArcButton {
                th: barTheme; text: "返回控制台"; variant: "ghost"; size: "sm"
                onClicked: root.navigate("overview")
            }
            Text {
                renderType: Text.NativeRendering; font.family: "Microsoft YaHei"
                anchors.verticalCenter: parent.verticalCenter
                text: "arc 完整后台 · 数据源为本实例实时读数"
                color: barTheme.c("TextSecondary")
                font.pixelSize: barTheme.design("TypeSM")
            }
        }
        Row {
            anchors.right: parent.right
            anchors.rightMargin: 14
            anchors.verticalCenter: parent.verticalCenter
            spacing: 8
            Arc.ArcThemeSwitcher {
                th: barTheme
                dark: app.startDark
                onChangeRequested: function (nextDark) { app.setDark(nextDark) }
            }
            Arc.ArcSegmented {
                th: barTheme
                width: 236
                value: String(app.startAccent)
                options: [
                    { value: "0", label: "0" }, { value: "1", label: "1" },
                    { value: "2", label: "2" }, { value: "3", label: "3" },
                    { value: "4", label: "4" }, { value: "5", label: "5" },
                    { value: "6", label: "6" }, { value: "7", label: "7" }
                ]
                onActivated: function (v) { app.setAccent(parseInt(v)) }
            }
        }
    }

    Arc.ArcAdminApp {
        id: app
        width: root.width
        height: root.height - 40
        y: 40
        startDark: true
        startAccent: 2
        section: "dashboard"

        customersData: root.arcData ? root.arcData.customers : []
        dashboardData: root.arcData ? root.arcData.dashboard
            : { kpis: [], days: [], revenue: [], previous: [], context: "" }
        workspaceData: root.arcData ? root.arcData.workspace
            : { name: "", seatLimit: 4, owner: "", ownerRole: "",
                members: [], invites: [], roles: [], permissionGroups: [] }
        billingData: root.arcData ? root.arcData.billing
            : { plan: "", seats: "", price: "", renews: "", paymentMethod: "",
                expires: "", billingEmail: "", invoices: [] }
    }
}
