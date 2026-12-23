pragma ComponentBehavior: Bound

import QtQuick

// 状态栏 · 滚动容器（2026-11-07）
//
// 从 IslandContainerView.qml 拆出来只为守 200 行红线：四型容器里只有它需要
// Flickable，而 Flickable 的委托重复了 Host 的全部入参（约 17 行 × 一份）。
// 拆开也让"这一型只影响桌面上永远用不到的场景"这件事一目了然。
//
// 何时会出现超宽：C++ 侧按内容算岛宽（island_bar_geometry.h::idleBarWidth 夹
// [680,1100]），组件多到算不下时会被夹到 1100 —— 超出那部分在此可拖出来。
// 1024 老屏夹到 1008（2026-11-05 修的左溢出），同理。
Item {
    id: root

    property var childrenNodes: []
    property int rowIndex: 0
    property var path: []
    property var th: null
    property var registry: []
    property var bridge: null
    property var dashboard: null
    property var mediaState: null
    property var dateInfo: null
    property var countdownInfo: null
    property var weatherInfo: null
    property var automationRef: null

    // ⚠️ 同 carousel：不声明 implicit 尺寸 + Flickable{anchors.fill} = 根 0×0 闭环，
    // 一像素都不画。按 scrollRow（横排子项）的尺寸算。
    implicitWidth: scrollRow.implicitWidth
    implicitHeight: scrollRow.implicitHeight

    Flickable {
        anchors.fill: parent
        contentWidth: scrollRow.implicitWidth
        contentHeight: height
        boundsBehavior: Flickable.StopAtBounds
        flickableDirection: Flickable.HorizontalFlick
        clip: true

        Row {
            id: scrollRow
            spacing: 8
            Repeater {
                model: root.childrenNodes
                delegate: IslandComponentHost {
                    // pragma ComponentBehavior: Bound 下 index/modelData 不再隐式注入，
                    // 不声明 required 就 ReferenceError → Qt 6 静默丢弃整个 delegate（不报错）。
                    required property int index
                    required property var modelData
                    node: modelData
                    rowIndex: root.rowIndex
                    path: root.path.concat([index])
                    th: root.th
                    registry: root.registry
                    bridge: root.bridge
                    dashboard: root.dashboard
                    mediaState: root.mediaState
                    dateInfo: root.dateInfo
                    countdownInfo: root.countdownInfo
                    weatherInfo: root.weatherInfo
                    automationRef: root.automationRef
                }
            }
        }
    }
}
