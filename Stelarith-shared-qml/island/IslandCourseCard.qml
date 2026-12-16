import QtQuick 2.15
import "."
pragma ComponentBehavior: Bound
// 第十三批：课程/时段/进度条收进一个 Grid+Repeater+delegate；当前节展开+进度条+剩N分。
// 官方 basic.html：正在上的课程展开显示进度条+倒计时。包装层只接线（IslandRoot.qml:2874 不动）。
// §10.9：startMs/endMs/nowMs/progress/剩余/break* 全由 C++ 算好（IslandCourseProgress.h），本文件只 tick 走字+画 0..1 宽度。
Item {    id: card
    property var th: null
    property var info: ({})
    property string mode: "list"        // "list" 纵向 | "strip" 横向简称条
    property bool showHeader: true
    property bool showPick: false
    property var hub: null              // 选班桥（C++ 桥，显式注入，§10.9）
    property string headText: "今日课表"
    property string emptyText: "今天没有课表"
    property string fullHint: ""
    readonly property int pad: card.mode === "strip" ? 20 : 2
    readonly property var lessons: (card.info && card.info.lessons) ? card.info.lessons : []
    readonly property int count: (card.info && card.info.count !== undefined) ? Number(card.info.count) : card.lessons.length
    readonly property string weekText: (card.info && card.info.week) ? card.info.week : ""
    readonly property string nowTime: (card.info && card.info.nowTime) ? card.info.nowTime : ""
    readonly property color cFg: card.th ? card.th.fg : "#161616"
    readonly property color cSub: card.th ? card.th.sub : "#6E6E6E"
    readonly property color cAcc: card.th ? card.th.accent : "#6750A4"
    readonly property color cSurface: card.th ? card.th.surfaceVariant : "#2A2A2A"

    // 2026-12-15：剩余时间两档接上 island_tune（面 7）。此前 showRemain / remainFrom
    // 是只写不读的死控件 —— 拨完岛上照旧，这正是用户说的「组件选项和岛没有联动」。
    //   showRemain：off ⇒ 当前节不再显示「剩 N 分」
    //   remainFrom：>0 ⇒ 只有离下课不足这些分钟才显示（全程/提前5/10/15）
    // 管理端没有 islandTune 这个 context property ⇒ typeof 守卫，缺省按「显示、全程」。
    property int tuneTick: 0
    Connections {
        target: (typeof islandTune !== "undefined") ? islandTune : null
        enabled: target !== null
        function onTunedChanged() { card.tuneTick++ }
    }
    readonly property bool showRemain: { card.tuneTick
        return (typeof islandTune === "undefined")
               || islandTune.valueOf(7, "showRemain") !== "off" }
    readonly property int remainFrom: { card.tuneTick
        if (typeof islandTune === "undefined") return 0
        const n = parseInt(islandTune.valueOf(7, "remainFrom"), 10)
        return isNaN(n) ? 0 : n }

    // 剩余分钟（与 remainOf 同一套算法，别写两份 —— 两份必然漂移）
    function remainMinOf(ls) {
        const e = Number(ls && ls.endMs ? ls.endMs : 0)
        if (e <= 0) return -1
        return Math.ceil((e - card.liveNowMs) / 60000)
    }
    function showRemainFor(ls) {
        if (!card.showRemain) return false
        const m = card.remainMinOf(ls)
        if (card.remainFrom <= 0) return true          // 全程显示
        return m >= 0 && m <= card.remainFrom          // 只在触发窗口内显示
    }
    // 秒级滴答：C++ 给 epoch，续走用墙钟差；info 换掉重置 wallAtOpen 防双重计时。
    property int tick: 0; Timer { interval: 1000; repeat: true; running: true; onTriggered: card.tick++ }
    property double wallAtOpen: Date.now()
    // strip 全称提示：4s 自动收/再点同节收/换数据或形态清空（修「点一次永久挂着」）
    Timer { id: hintTimer; interval: 4000; onTriggered: card.fullHint = "" }
    onInfoChanged: { card.wallAtOpen = Date.now(); card.fullHint = "" }
    onModeChanged: card.fullHint = ""
    readonly property double liveNowMs: { card.tick
        const base = Number(card.info && card.info.nowMs ? card.info.nowMs : 0)
        return base > 0 ? base + (Date.now() - card.wallAtOpen) : Date.now() }
    function pOf(ls) {
        const s = Number(ls && ls.startMs ? ls.startMs : 0), e = Number(ls && ls.endMs ? ls.endMs : 0)
        if (e <= s) return Number(ls && ls.progress ? ls.progress : 0)
        const p = (card.liveNowMs - s) / (e - s)
        return p < 0 ? 0 : (p > 1 ? 1 : p) }
    function remainOf(ls) {
        const t = (ls && ls.remainingText) ? ls.remainingText : ""
        if (t) return t
        const e = Number(ls && ls.endMs ? ls.endMs : 0)
        if (e <= 0) return ""
        const left = Math.ceil((e - card.liveNowMs) / 60000)
        return left > 0 ? "剩 " + left + " 分" : "已结束" }
    // ── 表头 ──
    Item {
        id: head; visible: card.showHeader; height: card.showHeader ? 22 : 0
        anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
        anchors.leftMargin: card.pad; anchors.rightMargin: card.pad
        anchors.topMargin: card.mode === "strip" ? card.pad : 2
        Row {
            anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter; spacing: 8
            Text { anchors.verticalCenter: parent.verticalCenter; text: card.headText
                color: card.cFg; font.pixelSize: card.th ? card.th.fsTitle : 15
                font.weight: Font.Medium }
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                visible: card.showPick && !!(card.hub && card.hub.openTimetableHub)
                width: pickLabel.implicitWidth + 16; height: 20; radius: 10; color: card.cSurface
                Text { id: pickLabel; anchors.centerIn: parent; text: "选班"; color: card.cAcc
                    font.pixelSize: card.th ? card.th.fsNote : 12 }
                TapHandler { onTapped: card.hub.openTimetableHub() }
            }
            Text { anchors.verticalCenter: parent.verticalCenter; text: card.weekText
                color: card.mode === "strip" ? card.cAcc : card.cSub
                font.pixelSize: card.th ? card.th.fsNote : 12 }
        }
        Text { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
            text: card.mode === "strip" ? (card.count > 0 ? "共 " + card.count + " 节" : "") : ((card.info && card.info.breakText) ? card.info.breakText : card.nowTime)
            color: card.cSub; font.pixelSize: 11 }
    }
    Text { anchors.centerIn: parent; visible: card.lessons.length === 0
        text: card.emptyText; color: card.cSub; font.pixelSize: card.th ? card.th.fsNote : 12 }
    // ── 单一 Grid + 单一 Repeater：两种形态只是 columns 不同 ──
    Flickable {
        id: flick
        anchors.left: parent.left; anchors.right: parent.right
        anchors.top: head.bottom; anchors.topMargin: 8; anchors.bottom: parent.bottom
        anchors.bottomMargin: card.mode === "strip" ? card.pad : 0
        anchors.leftMargin: card.pad; anchors.rightMargin: card.pad
        clip: true; contentWidth: grid.width; contentHeight: grid.height
        flickableDirection: card.mode === "strip" ? Flickable.HorizontalFlick : Flickable.VerticalFlick
        boundsBehavior: Flickable.StopAtBounds; visible: card.lessons.length > 0
        Grid {
            id: grid
            columns: card.mode === "strip" ? Math.max(1, card.lessons.length) : 1
            rowSpacing: card.mode === "strip" ? 0 : 2; columnSpacing: card.mode === "strip" ? 6 : 0
            width: card.mode === "strip" ? implicitWidth : flick.width; height: implicitHeight
            Repeater {
                objectName: "rows"
                model: card.lessons
                delegate: Rectangle {
                    required property var modelData
                    readonly property bool isStrip: card.mode === "strip"
                    readonly property string rowState: modelData.state || ""
                    readonly property bool isActive: rowState === "now"
                    readonly property double p: card.pOf(modelData)
                    // strip 形态按可用宽均分：旧版 chip 用文字宽，长科目名会把 8 节挤出面板
                    // （2026-12-13 用户报「课程显示不全」）。下限 34 保首字可读。
                    readonly property real stripW: Math.max(34,
                        Math.floor((flick.width - (card.lessons.length - 1) * 6)
                                   / Math.max(1, card.lessons.length)))
                    width: isStrip ? stripW : grid.width
                    height: isStrip ? 30 : (isActive ? 44 : 28)
                    radius: isStrip ? 8 : 6
                    color: isActive
                           ? (isStrip ? card.cAcc : (card.th
                                ? (card.th.light ? Qt.rgba(0,0,0,0.06) : Qt.rgba(1,1,1,0.09))
                                : Qt.rgba(0.4,0.4,0.4,0.12)))
                           : (isStrip ? card.cSurface : Qt.rgba(0,0,0,0))
                    opacity: rowState === "done" ? (isStrip ? 0.45 : 0.55) : 1.0
                    Rectangle {
                        visible: isActive && !isStrip
                        anchors.left: parent.left; anchors.top: parent.top
                        anchors.bottom: parent.bottom; anchors.margins: 4
                        width: 3; radius: 1.5; color: card.cAcc
                    }
                    Text {
                        id: periodT; visible: !isStrip
                        anchors.left: parent.left; anchors.leftMargin: 12
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.verticalCenterOffset: isActive ? -7 : 0
                        width: 34; text: modelData.period; color: card.cSub
                        font.pixelSize: 11; elide: Text.ElideRight
                    }
                    Text {
                        id: chipLabel
                        anchors.left: isStrip ? undefined : periodT.right
                        anchors.leftMargin: isStrip ? 0 : 6
                        anchors.horizontalCenter: isStrip ? parent.horizontalCenter : undefined
                        anchors.right: isStrip ? undefined : timeT.left
                        anchors.rightMargin: isStrip ? 0 : 8
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.verticalCenterOffset: (!isStrip && isActive) ? -7 : 0
                        text: isStrip ? (modelData.subjectAbbr || modelData.subject || "") : (modelData.subject || "")
                        color: isActive ? (isStrip ? (card.th ? (card.th.onAccent || "#1B1B1B")
                                                      : "#1B1B1B") : card.cAcc)
                                        : (rowState === "done" ? card.cSub : card.cFg)
                        font.pixelSize: card.th ? (isStrip ? card.th.fsBodyLg : card.th.fsBody) : 13
                        font.weight: (isActive || rowState === "next") ? Font.Bold : Font.Medium
                        elide: Text.ElideRight; maximumLineCount: 1
                    }
                    Text {
                        id: timeT; visible: !isStrip
                        anchors.right: parent.right; anchors.rightMargin: 10
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.verticalCenterOffset: isActive ? -7 : 0
                        text: (modelData.start || "") + "–" + (modelData.end || "")
                        color: card.cSub; font.pixelSize: 11
                    }
                    Rectangle {
                        id: barBg
                        anchors.left: parent.left; anchors.right: parent.right
                        anchors.bottom: parent.bottom; anchors.margins: isStrip ? 3 : 0
                        height: isActive ? (isStrip ? 3 : 5) : 3; radius: 1.5
                        visible: !isStrip || isActive
                        color: card.th ? (card.th.light ? Qt.rgba(0,0,0,0.08) : Qt.rgba(1,1,1,0.10))
                                       : Qt.rgba(0.5,0.5,0.5,0.15)
                        Rectangle {
                            objectName: "barFill"
                            anchors.left: parent.left; anchors.top: parent.top
                            anchors.bottom: parent.bottom
                            width: parent.width * p; radius: 1.5; color: card.cAcc
                            visible: p > 0
                            Behavior on width { NumberAnimation { duration: 850; easing.type: Easing.Linear } }
                        }
                    }
                    Text { visible: isActive && !isStrip && card.showRemainFor(modelData)
                        anchors.left: periodT.left; anchors.bottom: parent.bottom
                        anchors.bottomMargin: 8; text: card.remainOf(modelData)
                        color: card.cAcc; font.pixelSize: 11 }
                    TapHandler {
                        onTapped: if (isStrip) {
                            const text = (modelData.period || "") + " / " + (modelData.subject || "")
                                + (modelData.end ? "（到 " + modelData.end + "）" : "");
                            card.fullHint = (card.fullHint === text) ? "" : text;
                            if (card.fullHint !== "") hintTimer.restart(); else hintTimer.stop();
                        }
                    }
                }
            }
        }
    }
    // 课间：两节之间也走同一条时间轴（官方只讲课程，本项目补完）。
    Rectangle {
        visible: card.mode === "list" && !!(card.info && card.info.breakText)
                 && card.lessons.length > 0
        anchors.right: parent.right; anchors.bottom: parent.bottom
        anchors.rightMargin: card.pad; anchors.bottomMargin: 2
        width: 120; height: 3; radius: 1.5; color: Qt.rgba(0.5,0.5,0.5,0.15)
        Rectangle { objectName: "breakFill"
            anchors.left: parent.left; anchors.top: parent.top; anchors.bottom: parent.bottom
            width: parent.width * Number(card.info && card.info.breakProgress ? card.info.breakProgress : 0)
            radius: 1.5; color: card.cAcc }
    }
    // 全称提示行：点它/再点课程即收，4s 自动收
    Text { visible: card.mode === "strip" && card.fullHint !== ""
        anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
        anchors.margins: card.pad; text: card.fullHint; color: card.cSub
        font.pixelSize: card.th ? card.th.fsNote : 12; elide: Text.ElideRight
        TapHandler { onTapped: { card.fullHint = ""; hintTimer.stop() } } }
}
