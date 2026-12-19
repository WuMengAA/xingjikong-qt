import QtQuick 2.15
import "."

// 状态栏 · 全屏公告面（Fullscreen，2026-10-17）：Display 字号居中、底色由 C++ 按 severity 给；
// 配色是双绘 parity 的一部分（见 island.cpp::paintBigForm），改一处必须改两处。
Item {
    id: fullFace
    objectName: "islandFullFace"

    property var    th: null
    property string icon: ""
    property string title: ""
    property string desc: ""
    property string severity: ""
    property var    actions: []
    property var    bridgeRef: null
    // 2026-10-17「通知写上时间」：发生时刻。全屏是公告板，时间放**右上角**、
    // 字号跟描述同级 —— 最后一排看不清的字等于没写，不做 10px 小字。
    property string time: ""
    property string _bellKey: ""
    readonly property real bellCenterX: col.x + bellIcon.x + bellIcon.width / 2
    readonly property real bellCenterY: col.y + bellIcon.y + bellIcon.height / 2

    IslandRevealTimeline {
        id: intro
        duration: fullFace.th ? fullFace.th.durXLong : 600
        distance: 12
    }

    function _replay() {
        if (!fullFace.visible) return
        intro.play()
        fullFace.maybePlayBell()
    }
    function resetIntro() {
        intro.reset()
        fullFace._bellKey = ""
        bellIcon.stop()
        bellSwing.stop()
    }

    function maybePlayBell() {
        if (!fullFace.visible) return
        var k = fullFace.icon + "|" + fullFace.title + "|" + fullFace.severity + "|" + fullFace.time
        if (k === fullFace._bellKey) return
        fullFace._bellKey = k
        bellIcon.rotation = 0
        if (!bellIcon.play(fullFace.icon)) bellSwing.restart()
        else bellSwing.stop()
    }

    Component.onCompleted: _replay()
    onVisibleChanged: {
        if (visible) _replay()
        else { fullFace._bellKey = ""; bellIcon.stop(); bellSwing.stop() }
    }
    onTitleChanged: _replay()
    onDescChanged: _replay()
    onIconChanged: _replay()
    onTimeChanged: _replay()
    onActionsChanged: _replay()

    // 全屏是强提示：文字用**纯白/纯黑**而不是主题 fg（红/绿底上主题色会发灰）
    // 2026-11-05 修「浅色主题下红底黑字看不清」（用户报「风格没有适配」的实证条目）：
    //   severity 非空 ⇒ 底色被换成 severityUrgent/Inform/Remind，三者都是**深色**
    //   （见 IslandTheme.qml :70-72），此时必须用白字，不能再跟 light 走。
    //   否则浅色主题下是深红底 #B2261E 配 #0A0A0A —— 离线探针实测
    //   标题对比度 3.01:1、描述 1.74:1（WCAG AA 正文要 4.5:1），教室后排直接糊成一片。
    //   ⚠️ 与 island.cpp::paintBigForm 的 fg/sub 同口径（双绘 parity 铁律，改这里必须改那里）。
    readonly property color onColor: fullFace.th ? fullFace.th.notice.ink(fullFace.severity)
                                                 : (fullFace.severity !== "" ? "#FFFFFF" : "#0A0A0A")
    readonly property color onSub: fullFace.th ? fullFace.th.notice.inkSub(fullFace.severity)
                                               : (fullFace.severity !== "" ? Qt.rgba(1, 1, 1, 0.86) : "#3A3A3A")

    Column {
        id: col
        anchors.centerIn: parent
        width: Math.min(parent.width * 0.72, 900)
        spacing: 0

        MotionIconSlot {
            id: bellIcon
            objectName: "fullFaceBell"
            name: fullFace.icon
            tint: fullFace.onColor
            px: 56
            visible: fullFace.icon !== ""
            anchors.horizontalCenter: parent.horizontalCenter
            rotation: 0
            transformOrigin: Item.Center
            opacity: intro.iconP
            scale: 0.78 + 0.22 * intro.iconP
        }

        SequentialAnimation {
            id: bellSwing
            loops: 2
            NumberAnimation { target: bellIcon; property: "rotation"; from: 0; to: -12; duration: 80; easing.type: Easing.InOutSine }
            NumberAnimation { target: bellIcon; property: "rotation"; from: -12; to: 10; duration: 100; easing.type: Easing.InOutSine }
            NumberAnimation { target: bellIcon; property: "rotation"; from: 10; to: -8; duration: 100; easing.type: Easing.InOutSine }
            NumberAnimation { target: bellIcon; property: "rotation"; from: -8; to: 0; duration: 90; easing.type: Easing.InOutSine }
        }

        Item {
            width: 1
            height: fullFace.icon !== "" ? 28 : 0
        }

        Text {
            objectName: "fullTitle"
            width: parent.width
            visible: fullFace.title !== ""
            text: fullFace.title
            color: fullFace.onColor
            font.pixelSize: fullFace.th ? fullFace.th.fsTitleLg : 36
            font.weight: Font.Bold
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            maximumLineCount: 3
            elide: Text.ElideRight
            lineHeight: 0.95
            opacity: intro.titleP
            transform: Translate { y: intro.offset(intro.titleP) }
        }

        Item {
            width: 1
            height: (fullFace.title !== "" && fullFace.desc !== "") ? 26 : 0
        }

        Text {
            objectName: "fullDesc"
            width: parent.width
            visible: fullFace.desc !== ""
            text: fullFace.desc
            color: fullFace.onSub
            font.pixelSize: fullFace.th ? fullFace.th.fsTitleSm : 18
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            maximumLineCount: 4
            elide: Text.ElideRight
            opacity: intro.descP
            transform: Translate { y: intro.offset(intro.descP) }
        }

        Item {
            width: 1
            height: fullFace.actions.length > 0 ? 36 : 0
        }

        Row {
            id: btnRow
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 10
            visible: fullFace.actions.length > 0
            // 全屏下按钮要够大（远距离可点）；scale 不改 implicitWidth，
            // 所以这里必须配 transformOrigin: Center，否则放大后会整体偏右下。
            scale: 1.35
            transformOrigin: Item.Center
            opacity: intro.extraP
            transform: Translate { y: intro.offset(intro.extraP) }

            Repeater {
                model: fullFace.actions
                delegate: ActionButton {
                    theme: fullFace.th
                    label: modelData && modelData.label ? modelData.label : String(modelData)
                    role: modelData && modelData.role ? modelData.role
                                                      : (index === 0 ? "primary" : "secondary")
                    onClicked: {
                        if (fullFace.bridgeRef && fullFace.bridgeRef.fireAction)
                            fullFace.bridgeRef.fireAction(label)
                    }
                }
            }
        }
    }

    // 发生时刻（右上角）：公告板语义 ⇒ 与描述同字号（fsTitleSm），不缩成小字。
    Text {
        id: fTime
        objectName: "fullTime"
        visible: fullFace.time !== ""
        anchors.right: parent.right
        anchors.rightMargin: 40
        anchors.top: parent.top
        anchors.topMargin: 32
        text: fullFace.time
        color: fullFace.onSub
        font.pixelSize: fullFace.th ? fullFace.th.fsTitleSm : 18
        opacity: intro.extraP
        transform: Translate { y: intro.offset(intro.extraP) }
    }

    Connections {
        target: fullFace.bridgeRef
        function onChanged() { fullFace.maybePlayBell() }
    }
}
