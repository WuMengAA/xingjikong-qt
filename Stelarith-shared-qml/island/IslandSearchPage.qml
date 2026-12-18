import QtQuick 2.15
import "."

// 状态栏点歌搜索页：原地变形在互动区下方，五态由宿主属性驱动（§10.9 只画 + 收点击）。
Item {
    id: searchPage
    property var host: null
    property Item belowItem: null
    visible: !!host && host.searchPageOn
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.rightMargin: host ? host.padH + 40 : 0
    anchors.top: belowItem ? belowItem.bottom : parent.top
    anchors.topMargin: visible ? 12 : 0
    height: visible && host ? host.searchH : 0

    IslandSearchBar {
        id: searchBar
        host: searchPage.host
    }

    IslandSearchBody {
        anchors.top: searchBar.bottom
        anchors.topMargin: 6
        host: searchPage.host
    }
}