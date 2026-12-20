// 状态栏 · 历史通知浮层（2026-11-17 恢复；2026-11-27 适配分类/未读）
// 独立顶层 Window；数据来自 bridge.history，分类筛选走 C++ setHistoryCategoryFilter。
import QtQuick 2.15
import QtQuick.Window 2.15
import "."
import "../arc-lite" as Arc
pragma ComponentBehavior: Bound
Window {
    id: win
    objectName: "historyOverlayRoot"
    visible: false
    width: 430
    // 高度跟随卡片内容：固定 560 时筛选行/页脚会被窗口底边裁掉（历史页实见）。
    height: cardBox.implicitHeight + 12
    flags: Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint | Qt.Tool
    color: "transparent"
    property var bridgeRef: null
    property bool dark: false
    property string cat: ""
    property bool unreadOnly: false
    Arc.ArcTheme { id: at; dark: win.dark; accentIndex: 1 }

    // 2026-11-28：浮层不再硬开硬关 —— 淡入淡出 + 卡片轻放大；关闭等动画完再隐藏。
    NumberAnimation { id: fadeIn; target: win; property: "opacity"; from: 0; to: 1; duration: 180; easing.type: Easing.OutCubic }
    NumberAnimation { id: cardIn; target: cardBox; property: "scale"; from: 0.97; to: 1; duration: 180; easing.type: Easing.OutCubic }
    SequentialAnimation {
        id: fadeOut
        NumberAnimation { target: win; property: "opacity"; from: 1; to: 0; duration: 150; easing.type: Easing.InCubic }
        ScriptAction { script: win.visible = false }
    }
    function open(gx, gy) {
        if (!win.bridgeRef || !win.bridgeRef.history) return
        // 2026-11-27：打开浮层时 Release 常丢在本窗焦点切换，显式松手，否则通知永不自动收。
        if (win.bridgeRef.notifyTouching) win.bridgeRef.notifyTouching(false)
        // 每次打开回到“全部”：上次的筛选不该让老师以为通知没了。
        win.cat = ""
        win.unreadOnly = false
        if (win.bridgeRef.setHistoryCategoryFilter) win.bridgeRef.setHistoryCategoryFilter("")
        win.x = Math.max(8, Math.min(gx - win.width / 2, Screen.width - win.width - 8))
        win.y = Math.min(gy + 8, Screen.height - win.height - 8)
        win.raise()
        win.opacity = 0
        win.visible = true
        fadeIn.start()
        cardIn.start()
    }
    function close() { fadeOut.start() }
    function historyCount() {
        return (win.bridgeRef && win.bridgeRef.history) ? win.bridgeRef.history.length : 0
    }
    function unreadCount() {
        return (win.bridgeRef && win.bridgeRef.historyUnreadCount) ? win.bridgeRef.historyUnreadCount : 0
    }
    function levelColor(level) {
        if (level === "error" || level === "urgent") return at.c("Danger")
        if (level === "warning") return at.c("Warning")
        if (level === "success") return at.a("accent")
        return at.c("TextMuted")
    }
    function pickCategory(c) {
        win.cat = c
        if (win.bridgeRef && win.bridgeRef.setHistoryCategoryFilter)
            win.bridgeRef.setHistoryCategoryFilter(c)
    }
    Arc.ArcCard {
        id: cardBox
        objectName: "historyCardBox"
        anchors.fill: parent
        anchors.margins: 6
        transformOrigin: Item.Center
        th: at
        title: "历史通知"
        description: win.historyCount() + " 条 / " + win.unreadCount() + " 条未读"
        // 分类筛选：全部 / 组件 / 消息 / 指令 / 告警 / 课表 / 系统（C++ 已按 category 过滤）
        // Flow 而不是 Row：chip 在 430 宽里放不下时自动换行，末枚不再被卡片右缘切掉。
        Flow {
            width: parent.width
            spacing: 6
            Repeater {
                model: [["", "全部"], ["组件", "组件"], ["消息", "消息"], ["指令", "指令"], ["告警", "告警"], ["课表", "课表"], ["系统", "系统"]]
                delegate: Arc.ArcButton {
                    required property var modelData
                    th: at
                    text: modelData[1]
                    variant: win.cat === modelData[0] ? "primary" : "ghost"
                    size: "sm"
                    onClicked: win.pickCategory(modelData[0])
                }
            }
            Arc.ArcButton {
                th: at
                text: win.unreadCount() > 0 ? "未读 " + win.unreadCount() : "未读"
                variant: win.unreadOnly ? "secondary" : "ghost"
                size: "sm"
                enabled: win.unreadCount() > 0
                onClicked: win.unreadOnly = !win.unreadOnly
            }
        }
        Flickable {
            id: flick
            width: parent.width
            height: 398
            clip: true
            contentWidth: width
            contentHeight: col.implicitHeight
            boundsBehavior: Flickable.StopAtBounds
            Column {
                id: col
                width: parent.width
                spacing: 6
                Repeater {
                    id: histRep
                    objectName: "historyRepeater"
                    model: win.bridgeRef ? win.bridgeRef.history : []
                    delegate: Rectangle {
                        id: rowDel
                        objectName: "historyRow"
                        width: col.width
                        required property var modelData
                        height: (!win.unreadOnly || modelData.read !== true) ? 64 : 0
                        visible: height > 0
                        x: ma.containsMouse ? 2 : 0
                        Behavior on x { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                        radius: at.t4(at.design("RadiusControl"), 0)
                        color: ma.containsMouse ? at.c("SurfaceMuted") : at.c("Background")
                        opacity: 1
                        Rectangle { anchors.left: parent.left; anchors.leftMargin: 2; anchors.verticalCenter: parent.verticalCenter; width: 3; height: 30; radius: 1.5; color: win.levelColor(modelData.level) }
                        Rectangle { anchors.left: parent.left; anchors.leftMargin: 10; anchors.top: parent.top; anchors.topMargin: 12; width: 7; height: 7; radius: 3.5; color: at.a("accent"); visible: modelData.read !== true }
                        Rectangle {
                            anchors.left: parent.left; anchors.leftMargin: 22; anchors.verticalCenter: parent.verticalCenter
                            width: 32; height: 32; radius: 16; color: at.c("SurfaceMuted")
                            SvgIcon { anchors.centerIn: parent; name: modelData.icon || "bell"; tint: win.levelColor(modelData.level); px: 16 }
                        }
                        Column {
                            anchors.left: parent.left; anchors.leftMargin: 64
                            anchors.right: parent.right; anchors.rightMargin: 74
                            anchors.verticalCenter: parent.verticalCenter; spacing: 3
                            Text {
                                width: parent.width
                                text: (modelData.fromAdmin === true ? "管理端 / "
                                       : (modelData.category === "组件" ? "组件 / " : "")) + (modelData.title || "（无标题）")
                                color: at.c("Foreground"); font.pixelSize: at.design("TypeSM")
                                font.weight: modelData.read !== true ? at.design("WeightMedium") : at.design("WeightRegular")
                                elide: Text.ElideRight
                            }
                            Text {
                                width: parent.width; text: modelData.desc || ""
                                color: at.c("TextSecondary"); font.pixelSize: at.design("TypeXS"); elide: Text.ElideRight
                            }
                        }
                        Text { anchors.right: parent.right; anchors.rightMargin: 8; anchors.top: parent.top; anchors.topMargin: 8; text: modelData.timeStr || ""; color: at.c("TextMuted"); font.pixelSize: at.design("TypeXS") }
                        MouseArea {
                            id: ma
                            anchors.fill: parent
                            hoverEnabled: true
                            onClicked: {
                                if (win.bridgeRef && win.bridgeRef.showHistoryById && modelData.id)
                                    win.bridgeRef.showHistoryById(modelData.id)
                                win.close()
                            }
                        }
                    }
                }
                Text {
                    visible: win.historyCount() === 0
                    anchors.horizontalCenter: parent.horizontalCenter
                    topPadding: 80
                    text: win.cat === "" ? "暂无历史通知" : "这个分类下还没有通知"
                    color: at.c("TextMuted")
                    font.pixelSize: at.design("TypeSM")
                }
            }
        }
        footer: Row {
            spacing: 8
            Arc.ArcButton {
                th: at; text: "全部已读"; variant: "secondary"; size: "sm"
                enabled: win.unreadCount() > 0
                onClicked: { if (win.bridgeRef && win.bridgeRef.markAllHistoryRead) win.bridgeRef.markAllHistoryRead() }
            }
            Arc.ArcButton { th: at; text: "关闭"; variant: "ghost"; size: "sm"; onClicked: win.close() }
        }
        showFooter: true
    }
}
