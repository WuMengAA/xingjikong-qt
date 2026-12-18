import QtQuick 2.15
import "."

// 状态栏点歌搜索页 · 内容区（空态 / 骨架 / 结果 / 无结果 / 超额）。
Item {
    id: searchBody
    property var host: null
    anchors.left: parent.left
    anchors.right: parent.right
    height: Math.max(60, host ? host.searchH - 40 : 60)

    Item {
        anchors.fill: parent
        visible: host.searchPhase === 0
        Column {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            spacing: 2
            Text {
                text: "热门歌曲"
                color: host.th.sub
                font.pixelSize: 11
            }
            Repeater {
                model: 3
                delegate: Rectangle {
                    width: searchBody.width
                    height: 30
                    radius: 8
                    color: hotMa.containsMouse
                        ? (host.th.light ? Qt.rgba(0, 0, 0, 0.06) : Qt.rgba(1, 1, 1, 0.10))
                        : Qt.rgba(0, 0, 0, 0)
                    Row {
                        anchors.left: parent.left
                        anchors.leftMargin: 8
                        anchors.right: parent.right
                        anchors.rightMargin: 8
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 8
                        Text {
                            text: index + 1
                            color: host.th.sub
                            font.pixelSize: 11
                            width: 10
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: host.searchCatalog[index].name + " - " + host.searchCatalog[index].artist
                            color: host.th.fg
                            font.pixelSize: host.th ? host.th.fsNote : 12
                            elide: Text.ElideRight
                            width: searchBody.width - 110
                        }
                    }
                    Text {
                        anchors.right: parent.right
                        anchors.rightMargin: 8
                        anchors.verticalCenter: parent.verticalCenter
                        text: "占位"
                        color: host.th.sub
                        font.pixelSize: 10
                    }
                    MouseArea {
                        id: hotMa
                        objectName: "abtn_hotrow"
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            var s = host.searchCatalog[index]
                            if (host.bridgeRef)
                                host.bridgeRef.submitSongRequest(s.name, s.artist, "hot")
                            host.searchQuotaUsed += 1
                            if (host.searchQuotaFull) host.searchPhase = 4
                        }
                    }
                }
            }
        }
    }

    Item {
        anchors.fill: parent
        visible: host.searchPhase === 1
        Column {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            spacing: 10
            Repeater {
                model: 3
                delegate: Rectangle {
                    width: searchBody.width * (index === 1 ? 0.85 : 0.7)
                    height: 14
                    radius: 7
                    color: host.th.light ? Qt.rgba(0, 0, 0, 0.08) : Qt.rgba(1, 1, 1, 0.12)
                }
            }
            Rectangle {
                width: searchBody.width * 0.4
                height: 10
                radius: 5
                color: host.th.light ? Qt.rgba(0, 0, 0, 0.06) : Qt.rgba(1, 1, 1, 0.08)
            }
        }
    }

    IslandSearchResults {
        anchors.fill: parent
        host: searchBody.host
    }

    Item {
        anchors.fill: parent
        visible: host.searchPhase === 3
        Column {
            anchors.centerIn: parent
            spacing: 6
            SvgIcon {
                anchors.horizontalCenter: parent.horizontalCenter
                name: "search"
                tint: host.th.sub
                px: 26
            }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: "没有找到相关歌曲"
                color: host.th.fg
                font.pixelSize: host.th ? host.th.fsNote : 12
            }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: "换个关键词试试"
                color: host.th.sub
                font.pixelSize: 11
            }
        }
    }

    Item {
        anchors.fill: parent
        visible: host.searchPhase === 4
        Column {
            anchors.centerIn: parent
            spacing: 6
            SvgIcon {
                anchors.horizontalCenter: parent.horizontalCenter
                name: "ban"
                tint: host.th.accent
                px: 26
            }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: "点歌已达上限（" + host.searchQuotaMax + " 首）"
                color: host.th.fg
                font.pixelSize: host.th ? host.th.fsNote : 12
                font.weight: Font.Medium
            }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: "明天再来，或先听大家点的歌"
                color: host.th.sub
                font.pixelSize: 11
            }
        }
    }
}