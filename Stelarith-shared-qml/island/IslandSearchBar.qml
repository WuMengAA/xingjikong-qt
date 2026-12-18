import QtQuick 2.15
import "."

// 状态栏点歌搜索页 · 顶部搜索行（返回 + 输入 pill + 清空）与 400ms 防抖。
Item {
    id: searchBar
    property var host: null
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.top: parent.top
    height: 34

    Rectangle {
        id: searchBack
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        width: 32; height: 32; radius: 16
        color: backMa.pressed
            ? (host.th.light ? Qt.rgba(0, 0, 0, 0.10) : Qt.rgba(1, 1, 1, 0.15))
            : (backMa.containsMouse
               ? (host.th.light ? Qt.rgba(0, 0, 0, 0.06) : Qt.rgba(1, 1, 1, 0.10))
               : Qt.rgba(0, 0, 0, 0))

        SvgIcon {
            anchors.centerIn: parent
            name: "chevron-right"
            rotation: 180
            tint: host.th.fg
            px: 16
        }

        MouseArea {
            id: backMa
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: host.searchOn = false
        }
    }

    Rectangle {
        anchors.left: searchBack.right
        anchors.leftMargin: 8
        anchors.right: searchClear.left
        anchors.rightMargin: 6
        anchors.verticalCenter: parent.verticalCenter
        height: 32
        radius: 16
        color: host.th.light ? Qt.rgba(0, 0, 0, 0.06) : Qt.rgba(1, 1, 1, 0.10)
        border.width: 1
        border.color: songSearchInput.activeFocus
            ? host.th.accent
            : (host.th.light ? Qt.rgba(0, 0, 0, 0.10) : Qt.rgba(1, 1, 1, 0.14))

        SvgIcon {
            id: searchIcon
            anchors.left: parent.left
            anchors.leftMargin: 10
            anchors.verticalCenter: parent.verticalCenter
            name: "search"
            tint: host.th.sub
            px: 13
        }

        TextInput {
            id: songSearchInput
            objectName: "songSearchInput"
            anchors.left: searchIcon.right
            anchors.leftMargin: 6
            anchors.right: parent.right
            anchors.rightMargin: 10
            anchors.verticalCenter: parent.verticalCenter
            color: host.th.fg
            font.pixelSize: host.th ? host.th.fsNote : 12
            selectionColor: host.th.accent
            clip: true

            Text {
                anchors.fill: parent
                verticalAlignment: Text.AlignVCenter
                text: "搜索歌曲或歌手"
                color: host.th.sub
                font.pixelSize: host.th ? host.th.fsNote : 12
                visible: songSearchInput.text.length === 0 && !songSearchInput.activeFocus
            }

            onTextEdited: {
                host.searchQuery = text
                if (text.trim().length === 0) {
                    host.searchPhase = 0
                } else {
                    host.searchPhase = 1
                    searchDebounce.restart()
                }
            }
            onAccepted: {
                if (host.searchQuery.trim().length === 0) { host.searchPhase = 0; return }
                host.searchPhase = 1
                searchDebounce.restart()
            }
        }
    }

    Rectangle {
        id: searchClear
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        width: 24; height: 24; radius: 12
        visible: songSearchInput.text.length > 0
        color: searchClearMa.pressed
            ? (host.th.light ? Qt.rgba(0, 0, 0, 0.10) : Qt.rgba(1, 1, 1, 0.15))
            : (searchClearMa.containsMouse
               ? (host.th.light ? Qt.rgba(0, 0, 0, 0.06) : Qt.rgba(1, 1, 1, 0.10))
               : Qt.rgba(0, 0, 0, 0))

        SvgIcon {
            anchors.centerIn: parent
            name: "x"
            tint: host.th.sub
            px: 12
        }

        MouseArea {
            id: searchClearMa
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: {
                songSearchInput.text = ""
                host.searchQuery = ""
                host.searchPhase = 0
                songSearchInput.forceActiveFocus()
            }
        }
    }

    Timer {
        id: searchDebounce
        interval: 400
        onTriggered: {
            if (host.searchQuery.trim().length === 0) host.searchPhase = 0
            else host.searchPhase = (host.searchResults.length > 0) ? 2 : 3
        }
    }
}