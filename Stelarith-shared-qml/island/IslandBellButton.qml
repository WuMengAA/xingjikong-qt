import QtQuick 2.15
import "."

// 状态栏 · 铃铛入口（2026-11-28 提取）
// 历史通知的唯一入口：点击 = 开历史；新未读 = 角标弹一下，铃铛轻摇。
// 只画 + 发信号，业务跳转仍由 IdleFace 接（§10.9）。
Item {
    id: bell
    objectName: "idleBell"
    property real size: 18
    width: size
    height: size
    property var th: null
    property int unread: 0
    property bool hovered: false
    signal tapped()
    IslandNoticeSpec { id: noticeSpec; theme: bell.th }

    // 2026-12-13（用户点单「通知图标没有融入到这一个体系当中」）：
    // 铃铛以前是裸图标，右侧工具钮却带圆底 + hover —— 同一条里两种交互语言。
    // 现在补上与 IslandMinimizeButton 同款圆底（0.10 常态 / 0.20 hover），
    // 图标 tint 同为 th.sub 半透，视觉上归一。
    Rectangle {
        anchors.centerIn: parent
        width: bell.size
        height: bell.size
        radius: bell.size / 2
        color: bell.th ? bell.th.fg : "#FAFAFA"
        opacity: bell.hovered ? 0.34 : 0.22
        Behavior on opacity { NumberAnimation { duration: bell.th ? bell.th.durShort : 160 } }
    }

    SvgIcon {
        id: icon
        visible: !motion.playing
        anchors.centerIn: parent
        name: "bell"
        tint: bell.th ? Qt.alpha(bell.th.fg, 0.82) : "#C8C8C8"
        px: Math.round(bell.size * 0.78)
        rotation: 0
        transformOrigin: Item.Center
    }

    // 通知专属：未读/点击时播手 K 铃铛动效（2.2s，播完释放图集）
    MotionIcon {
        id: motion
        anchors.centerIn: parent
        name: "bell"
        px: Math.round(bell.size * 0.92)
        rotation: 0
        transformOrigin: Item.Center
    }

    Timer {
        id: badgeTimer
        interval: 1800
        onTriggered: if (bell.unread > 0) badgePulse.restart()
    }

    Rectangle {
        id: badge
        visible: bell.unread > 0
        anchors.top: parent.top
        anchors.right: parent.right
        anchors.topMargin: -6
        anchors.rightMargin: -6
        width: Math.max(14, badgeTxt.implicitWidth + 6)
        height: 14
        radius: 7
        // 2026-12-13（用户点单「角标没有透明度显示渲染」）：实心红压过整条岛的
        // 半透明质感。降到 0.86 并把字压到 0.92 —— 仍是全条最醒目的点，但不刺眼。
        color: noticeSpec.accent("urgent")
        opacity: 0.86
        transformOrigin: Item.Center

        Text {
            id: badgeTxt
            anchors.centerIn: parent
            text: bell.unread > 99 ? "99+" : String(bell.unread)
            color: noticeSpec.ink("urgent")
            opacity: 0.92
            font.pixelSize: 9
            font.weight: Font.Medium
        }
    }

    SequentialAnimation {
        id: swing
        loops: 2
        NumberAnimation { target: icon; property: "rotation"; from: 0; to: -12; duration: 80; easing.type: Easing.InOutSine }
        NumberAnimation { target: icon; property: "rotation"; from: -12; to: 10; duration: 100; easing.type: Easing.InOutSine }
        NumberAnimation { target: icon; property: "rotation"; from: 10; to: -8; duration: 100; easing.type: Easing.InOutSine }
        NumberAnimation { target: icon; property: "rotation"; from: -8; to: 0; duration: 90; easing.type: Easing.InOutSine }
    }

    SequentialAnimation {
        id: badgePulse
        NumberAnimation { target: badge; property: "scale"; from: 1; to: 1.18; duration: 90; easing.type: Easing.OutCubic }
        NumberAnimation { target: badge; property: "scale"; from: 1.18; to: 1; duration: 120; easing.type: Easing.InOutSine }
    }

    onUnreadChanged: if (unread > 0) { badgeTimer.restart(); badgePulse.restart(); motion.play("bell"); swing.restart() }

    TapHandler {
        onTapped: {
            motion.play("bell")
            swing.restart()
            bell.tapped()
        }
    }

    // hover 只做视觉反馈，不吃点击（与 IslandMinimizeButton 同口径）
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.NoButton
        hoverEnabled: true
        onEntered: bell.hovered = true
        onExited: bell.hovered = false
    }
}


