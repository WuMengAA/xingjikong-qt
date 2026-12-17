import QtQuick 2.15
import "."

// 灵动岛 · 收起态通知卡（2026-11-27）：severity 分色/图标/标签 + 渠道 + 时间（56px 设计）。
// bridge 强类型字段驱动；只做展示映射，不解析 JSON、不联网。
Item {
    id: card

    property var bridgeRef: null
    property var mdata: ({})
    property var th: null

    property real introCardOpacity: 1
    property real introX: 12
    property real introTagOpacity: 1
    property real introTagOffset: 0
    property real introTitleOpacity: 1
    property real introTitleOffset: 0
    property real introDetailOpacity: 1
    property real introScale: 1
    readonly property int titleDelay: 0      // 2026-11-28：标题随首帧出现，不再延时 2 秒
    property string _introKey: ""

    opacity: introCardOpacity
    transform: Scale {
        origin.x: card.width / 2
        origin.y: card.height / 2
        xScale: card.introScale
        yScale: card.introScale
    }

    function playIntro() {
        introCardOpacity = 0.82
        introX = 12
        introTagOpacity = 1
        introTagOffset = 0
        introTitleOpacity = 1
        introTitleOffset = 0
        introDetailOpacity = 1
        introScale = 1
        badgeMotion.stop()
        if (badge) badge.rotation = 0
        badgeMotion.play(card.iconName)
        intro.restart()
    }
    function replayIcon() { badgeMotion.play(card.iconName) }   // 只播图标，不重播入场
    function maybePlayIntro() {
        if (!visible) return
        var k = timeText + "|" + titleText + "|" + severity + "|" + (bridgeRef ? bridgeRef.channel : "")
        if (k === _introKey) return
        _introKey = k
        playIntro()
    }
    Component.onCompleted: maybePlayIntro()
    onVisibleChanged: if (visible) maybePlayIntro(); else badgeMotion.stop()
    readonly property string severity: (bridgeRef && bridgeRef.severity)
        ? bridgeRef.severity : (mdata.severity || "")
    readonly property string titleText: (bridgeRef && bridgeRef.title)
        ? bridgeRef.title : (mdata.title || "收到通知")
    readonly property string descText: (bridgeRef && bridgeRef.desc)
        ? bridgeRef.desc : (mdata.desc || "")

    // 类型样式表：新增档位只改这里，不在各渲染分支里散落 if/else。
    readonly property var styles: ({
        "urgent": { label: "紧急", icon: "triangle-alert" },
        "inform": { label: "警告", icon: "info" },
        "remind": { label: "提醒", icon: "bell" },
        "":       { label: "通知", icon: "bell" }
    })
    readonly property var style: styles[card.severity] || styles[""]
    // 渠道优先于 severity 档位名；severity 仍由图标、底色、强调线表达。
    readonly property string typeText: (bridgeRef && bridgeRef.channel)
        ? bridgeRef.channel : style.label
    readonly property string timeText: (bridgeRef && bridgeRef.noticeTime)
        ? bridgeRef.noticeTime : ""
    readonly property string iconName: style.icon
    readonly property color accent: {
        if (!card.th) return "#4f9dff"
        if (card.severity === "urgent" || card.severity === "inform"
                || card.severity === "remind")
            return card.th.severityColor(card.severity)
        return card.th.accent
    }
    readonly property color soft: Qt.rgba(accent.r, accent.g, accent.b,
                                          card.th && card.th.light ? 0.10 : 0.16)

    // 左侧图标座：颜色/底色都由 severity 决定，扫一眼能分清轻重。
    Rectangle {
        id: badge
        width: 34
        height: 34
        radius: 10
        color: card.soft
        x: card.introX
        anchors.verticalCenter: parent.verticalCenter

        MotionIconSlot {
            id: badgeMotion
            anchors.centerIn: parent
            name: card.iconName
            tint: card.accent
            px: 22
        }
    }

    IslandNoticeIntro {
        id: intro
        panel: card
        bell: badge
        titleDelay: card.titleDelay
    }

    Column {
        anchors.left: badge.right
        anchors.leftMargin: 8
        anchors.right: typeTag.left
        anchors.rightMargin: 4
        anchors.verticalCenter: parent.verticalCenter
        spacing: 3

        Text {
            width: parent.width
            text: card.titleText
            color: card.th ? card.th.fg : "#ffffff"
            font.family: "Microsoft YaHei UI"
            font.pixelSize: card.th ? card.th.fsTitle : 15
            font.weight: Font.Bold
            renderType: Text.NativeRendering
            elide: Text.ElideRight
            opacity: card.introTitleOpacity
            transform: Translate { y: card.introTitleOffset }
        }

        Text {
            width: parent.width
            visible: text !== ""
            text: card.descText
            color: card.th ? card.th.sub : "#9aa7b8"
            font.family: "Microsoft YaHei UI"
            font.pixelSize: card.th ? card.th.fsNote : 12
            renderType: Text.NativeRendering
            elide: Text.ElideRight
            opacity: card.introDetailOpacity
        }
    }

    // 右上类型标签：优先渠道（课程提醒/考试），无渠道时显示通知级别。
    Text {
        id: typeTag
        x: parent.width - width - 12 + card.introTagOffset
        anchors.top: parent.top
        anchors.topMargin: 8
        width: Math.min(implicitWidth, 52)
        text: card.typeText
        color: card.accent
        font.family: "Microsoft YaHei UI"
        font.pixelSize: card.th ? card.th.fsNote - 2 : 10
        font.weight: Font.DemiBold
        renderType: Text.NativeRendering
        horizontalAlignment: Text.AlignRight
        elide: Text.ElideRight
        opacity: card.introTagOpacity
    }

    // 通知时间：贴类型标签下方，保留旧版「通知写上时间」的信息。
    Text {
        visible: text !== ""
        anchors.right: parent.right
        anchors.rightMargin: 12
        anchors.top: typeTag.bottom
        anchors.topMargin: 3
        text: card.timeText
        color: card.th ? card.th.sub : "#9aa7b8"
        font.family: "Microsoft YaHei UI"
        font.pixelSize: card.th ? card.th.fsNote - 2 : 10
        renderType: Text.NativeRendering
        horizontalAlignment: Text.AlignRight
        opacity: card.introDetailOpacity
    }

    // 底部强调线：把"这是一条有 severity 的通知"收在视觉底部，不占正文宽度。
    Rectangle {
        anchors.left: badge.left
        anchors.right: parent.right
        anchors.rightMargin: 12
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 5
        height: 2
        radius: 1
        color: card.accent
        opacity: 0.55
    }

    Connections {
        target: card.bridgeRef
        function onChanged() { card.maybePlayIntro() }
    }
}
