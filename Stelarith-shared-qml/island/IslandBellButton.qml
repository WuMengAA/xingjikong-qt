import QtQuick 2.15
import "."

// 灵动岛 · 铃铛入口（2026-11-28 提取）
// 历史通知的唯一入口：点击 = 开历史；新未读 = 角标弹一下，铃铛轻摇。
// 只画 + 发信号，业务跳转仍由 IdleFace 接（§10.9）。
Item {
    id: bell
    objectName: "idleBell"
    width: 16
    height: 16
    property var th: null
    property int unread: 0
    signal tapped()

    SvgIcon {
        id: icon
        anchors.centerIn: parent
        name: "bell"
        tint: bell.th ? bell.th.sub : "#C8C8C8"
        px: 16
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
        color: "#E24B4A"
        transformOrigin: Item.Center

        Text {
            id: badgeTxt
            anchors.centerIn: parent
            text: bell.unread > 99 ? "99+" : String(bell.unread)
            color: "#FFFFFF"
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

    onUnreadChanged: if (unread > 0) { badgeTimer.restart(); badgePulse.restart(); swing.restart() }

    TapHandler {
        onTapped: {
            swing.restart()
            bell.tapped()
        }
    }
}
