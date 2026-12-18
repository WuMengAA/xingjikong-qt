import QtQuick 2.15
import "."

// 状态栏点歌搜索页 · 态2 结果列表。
Item {
    id: resultsPage
    property var host: null
    visible: !!host && host.searchPhase === 2

    Column {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        spacing: 4
        Text {
            text: "找到 " + host.searchResults.length + " 首"
            color: host.th.sub
            font.pixelSize: 11
        }
        Repeater {
            model: host.searchResults
            delegate: Rectangle {
                width: resultsPage.width
                height: 30
                radius: 8
                color: resMa.containsMouse
                    ? (host.th.light ? Qt.rgba(0, 0, 0, 0.06) : Qt.rgba(1, 1, 1, 0.10))
                    : Qt.rgba(0, 0, 0, 0)

                Row {
                    anchors.left: parent.left
                    anchors.leftMargin: 8
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 6
                    SvgIcon {
                        name: "music"
                        tint: host.th.sub
                        px: 13
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: modelData.name + " - " + modelData.artist
                        color: host.th.fg
                        font.pixelSize: host.th ? host.th.fsNote : 12
                        elide: Text.ElideRight
                        width: resultsPage.width - 132
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: modelData.dur
                        color: host.th.sub
                        font.pixelSize: 10
                    }
                }

                Rectangle {
                    anchors.right: parent.right
                    anchors.rightMargin: 6
                    anchors.verticalCenter: parent.verticalCenter
                    width: 44; height: 22; radius: 11
                    opacity: host.searchQuotaFull ? 0.4 : 1
                    color: reqMa.pressed
                        ? Qt.darker(host.th.accent, 1.15)
                        : (reqMa.containsMouse ? Qt.lighter(host.th.accent, 1.1) : host.th.accent)

                    Text {
                        anchors.centerIn: parent
                        text: "点歌"
                        color: host.th.light ? "#FFFFFF" : "#161616"
                        font.pixelSize: 11
                        font.weight: Font.Medium
                    }

                    MouseArea {
                        id: reqMa
                        objectName: "abtn_songrow"
                        anchors.fill: parent
                        hoverEnabled: !host.searchQuotaFull
                        enabled: !host.searchQuotaFull
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (host.bridgeRef)
                                host.bridgeRef.submitSongRequest(modelData.name, modelData.artist, "search")
                            host.searchQuotaUsed += 1
                            if (host.searchQuotaFull) host.searchPhase = 4
                        }
                    }
                }

                MouseArea {
                    id: resMa
                    anchors.fill: parent
                    z: -1
                    hoverEnabled: true
                }
            }
        }
    }
}