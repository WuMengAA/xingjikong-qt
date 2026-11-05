import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic
import QtShadcn

// 管理端主窗口（admin · 用户 m07138 裁决：工程/target/exe/主窗口统一 admin）。
// 外壳三栏（用户 m07543 裁决，写进 README 作唯一真源）：
//   侧栏 240 / 顶栏 56 / 内容区 padding 24。
// 唯一设计语言 qtshadcn；md3 废弃必删。QML 只画图 + 调 C++ Q_INVOKABLE（§10.9）。
ApplicationWindow {
    id: win

    width: 1280
    height: 800
    minimumWidth: 960
    minimumHeight: 600
    visible: true
    title: "星集控 · 管理端"

    // 浅色是默认（用户 m07543 裁决）；--dark 只在隔离验收时覆盖本次启动，
    // 用来给「可切深色」留渲染实证，不改变默认值、也不改 SettingsPage 的开关语义。
    QtShadcnTheme { id: theme; mode: (typeof startDark !== "undefined" && startDark) ? "dark" : "light" }

    color: theme.background

    // 启动页由 main.cpp 注入（--page）；截图模式可指定要验收的页面。
    property string initialPage: typeof startPage !== "undefined" ? startPage : "overview"
    property int currentIndex: 0

    readonly property var navModel: [
        { id: "overview", title: "设备 / 总览", icon: "layout-grid", page: "pages/OverviewPage.qml" },
        { id: "control",  title: "控制",       icon: "sliders",      page: "pages/ControlPage.qml" },
        { id: "notify",   title: "通知 / 岛",  icon: "bell",         page: "pages/NotifyPage.qml" },
        { id: "media",    title: "媒体 / 课件",icon: "image",        page: "pages/MediaPage.qml" },
        { id: "plan",     title: "计划 / 自动化", icon: "calendar",   page: "pages/PlanPage.qml" },
        { id: "settings", title: "设置",       icon: "settings",     page: "pages/SettingsPage.qml" }
    ]

    function goTo(id) {
        for (let i = 0; i < win.navModel.length; ++i) {
            if (win.navModel[i].id === id) { win.currentIndex = i; return; }
        }
        win.currentIndex = 0;
    }

    Component.onCompleted: win.goTo(win.initialPage)

    // ── 侧栏 240 ───────────────────────────────────────────────
    Rectangle {
        id: sidebar
        width: 240
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        color: theme.card
        border.width: 0

        // 发丝分隔线（不是边框，§9.4 既有特许同理）
        Rectangle {
            width: 1
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            color: theme.border
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: theme.spacingMd
            spacing: theme.spacingMd

            RowLayout {
                Layout.fillWidth: true
                Layout.preferredHeight: 40
                spacing: theme.spacingSm
                Rectangle {
                    width: 28
                    height: 28
                    radius: theme.radius
                    color: theme.primary
                    ShadcnIcon {
                        anchors.centerIn: parent
                        name: "grid"
                        size: 16
                        color: theme.primaryForeground
                    }
                }
                ShadcnLabel {
                    text: "星集控"
                    font.pixelSize: 16
                    font.bold: true
                    Layout.fillWidth: true
                }
            }

            ShadcnSeparator { Layout.fillWidth: true }

            Column {
                Layout.fillWidth: true
                spacing: theme.spacingXs
                Repeater {
                    model: win.navModel
                    delegate: NavItem {
                        required property var modelData
                        required property int index
                        width: parent ? parent.width : 240
                        iconName: modelData.icon
                        label: modelData.title
                        selected: win.currentIndex === index
                        dark: theme.mode === "dark"
                        onActivated: win.currentIndex = index
                    }
                }
            }

            Item { Layout.fillHeight: true }   // 底部留白

            ShadcnLabel {
                text: "管理端 admin · 0.1.0"
                variant: ShadcnLabel.Variant.Muted
                size: ShadcnLabel.Size.Small
            }
        }
    }

    // ── 顶栏 56 ───────────────────────────────────────────────
    Rectangle {
        id: topbar
        height: 56
        anchors.top: parent.top
        anchors.left: sidebar.right
        anchors.right: parent.right
        color: theme.background

        Rectangle {
            height: 1
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            color: theme.border
        }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 24
            anchors.rightMargin: 24
            spacing: theme.spacingSm

            ShadcnLabel {
                text: win.navModel[win.currentIndex].title
                font.pixelSize: 18
                font.bold: true
                Layout.fillWidth: true
            }
            ShadcnBadge {
                text: bridge.connected ? "已连接" : "未连接"
                variant: bridge.connected
                    ? ShadcnBadge.Variant.Default
                    : ShadcnBadge.Variant.Destructive
            }
            ShadcnLabel {
                text: "设备 " + bridge.onlineCount + "/" + bridge.deviceCount
                variant: ShadcnLabel.Variant.Muted
                size: ShadcnLabel.Size.Small
            }
            ShadcnButton {
                text: ""
                iconName: theme.mode === "dark" ? "sun" : "moon"
                size: ShadcnButton.Size.Icon
                variant: ShadcnButton.Variant.Ghost
                onClicked: ThemeManager.mode = theme.mode === "dark" ? "light" : "dark"
            }
        }
    }

    // ── 内容区（padding 24）─────────────────────────────────────
    Rectangle {
        anchors.top: topbar.bottom
        anchors.left: sidebar.right
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        color: theme.background

        StackLayout {
            id: stack
            anchors.fill: parent
            anchors.margins: 24
            currentIndex: win.currentIndex

            Repeater {
                model: win.navModel
                delegate: Loader {
                    required property var modelData
                    width: stack.width
                    height: stack.height
                    source: modelData.page
                    asynchronous: false
                }
            }
        }
    }
}
