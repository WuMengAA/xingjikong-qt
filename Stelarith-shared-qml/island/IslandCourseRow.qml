import QtQuick 2.15
pragma ComponentBehavior: Bound

// 状态栏课表行：list/strip 共用的单节 delegate；数据全由宿主与 C++ 算好。
Rectangle {
    id: row
    required property var modelData
    property var host: null
    readonly property bool isStrip: host && host.mode === "strip"
    readonly property string rowState: modelData.state || ""
    readonly property bool isActive: rowState === "now"
    readonly property double p: host ? host.pOf(modelData) : 0
    // strip 按可用宽均分，下限 34 保首字可读（2026-12-13 修课程显示不全）。
    readonly property real stripW: host ? Math.max(34,
        Math.floor((host.flickWidth - (host.lessons.length - 1) * 6)
                   / Math.max(1, host.lessons.length))) : 34
    width: isStrip ? stripW : host.gridWidth
    height: isStrip ? 30 : (isActive ? 44 : 28)
    radius: isStrip ? 8 : 6
    color: isActive
           ? (isStrip ? host.cAcc : (host.th
                ? (host.th.light ? Qt.rgba(0,0,0,0.06) : Qt.rgba(1,1,1,0.09))
                : Qt.rgba(0.4,0.4,0.4,0.12)))
           : (isStrip ? host.cSurface : Qt.rgba(0,0,0,0))
    opacity: rowState === "done" ? (isStrip ? 0.45 : 0.55) : 1.0
    Rectangle {
        visible: row.isActive && !row.isStrip
        anchors.left: parent.left; anchors.top: parent.top
        anchors.bottom: parent.bottom; anchors.margins: 4
        width: 3; radius: 1.5; color: row.host.cAcc
    }
    Text {
        id: periodT; visible: !row.isStrip
        anchors.left: parent.left; anchors.leftMargin: 12
        anchors.verticalCenter: parent.verticalCenter
        anchors.verticalCenterOffset: row.isActive ? -7 : 0
        width: 34; text: row.modelData.period; color: row.host.cSub
        font.pixelSize: 11; elide: Text.ElideRight
    }
    Text {
        anchors.left: row.isStrip ? undefined : periodT.right
        anchors.leftMargin: row.isStrip ? 0 : 6
        anchors.horizontalCenter: row.isStrip ? parent.horizontalCenter : undefined
        anchors.right: row.isStrip ? undefined : timeT.left
        anchors.rightMargin: row.isStrip ? 0 : 8
        anchors.verticalCenter: parent.verticalCenter
        anchors.verticalCenterOffset: (!row.isStrip && row.isActive) ? -7 : 0
        text: row.isStrip ? (row.modelData.subjectAbbr || row.modelData.subject || "")
                          : (row.modelData.subject || "")
        color: row.isActive ? (row.isStrip ? (row.host.th ? (row.host.th.onAccent || "#1B1B1B")
                                                          : "#1B1B1B") : row.host.cAcc)
                            : (row.rowState === "done" ? row.host.cSub : row.host.cFg)
        font.pixelSize: row.host.th ? (row.isStrip ? row.host.th.fsBodyLg : row.host.th.fsBody) : 13
        font.weight: (row.isActive || row.rowState === "next") ? Font.Bold : Font.Medium
        elide: Text.ElideRight; maximumLineCount: 1
    }
    Text {
        id: timeT; visible: !row.isStrip
        anchors.right: parent.right; anchors.rightMargin: 10
        anchors.verticalCenter: parent.verticalCenter
        anchors.verticalCenterOffset: row.isActive ? -7 : 0
        text: (row.modelData.start || "") + "–" + (row.modelData.end || "")
        color: row.host.cSub; font.pixelSize: 11
    }
    Rectangle {
        anchors.left: parent.left; anchors.right: parent.right
        anchors.bottom: parent.bottom; anchors.margins: row.isStrip ? 3 : 0
        height: row.isActive ? (row.isStrip ? 3 : 5) : 3; radius: 1.5
        visible: !row.isStrip || row.isActive
        color: row.host.th ? (row.host.th.light ? Qt.rgba(0,0,0,0.08) : Qt.rgba(1,1,1,0.10))
                           : Qt.rgba(0.5,0.5,0.5,0.15)
        Rectangle {
            objectName: "barFill"
            anchors.left: parent.left; anchors.top: parent.top
            anchors.bottom: parent.bottom
            width: parent.width * row.p; radius: 1.5; color: row.host.cAcc
            visible: row.p > 0
            Behavior on width { NumberAnimation { duration: 850; easing.type: Easing.Linear } }
        }
    }
    Text { visible: row.isActive && !row.isStrip && row.host.showRemainFor(row.modelData)
        anchors.left: periodT.left; anchors.bottom: parent.bottom
        anchors.bottomMargin: 8; text: row.host.remainOf(row.modelData)
        color: row.host.cAcc; font.pixelSize: 11 }
    TapHandler { onTapped: if (row.isStrip) row.host.toggleFullHint(row.modelData) }
}
