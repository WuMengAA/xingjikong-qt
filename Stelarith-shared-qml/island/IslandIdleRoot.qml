import QtQuick 2.15
import "."

// 灵动岛 · 轻量空闲根（2026-12-08）
// 只装配「顶部收起条」这一面，供启动/常驻空闲使用；完整 IslandRoot.qml（2970 行、
// 十余个面与历史窗口）在第一次有内容/展开时由 C++ setSource 升级加载。
// 目的：空闲胶囊 100ms 级上屏，不再为一张收起条付 2–4s 的整棵树构造费。
// 依赖：bridge / islandCapsule / panelSource 三个 context property（由 m_quick 注入）。
Item {
    id: root

    readonly property var bridgeRef: (typeof bridge !== "undefined" && bridge !== null) ? bridge : null
    readonly property bool _light: bridgeRef ? bridgeRef.light : false
    readonly property bool _minimized: bridgeRef ? bridgeRef.minimized === true : false

    IslandTheme { id: thLight; light: true }
    IslandTheme { id: thDark;  light: false }
    readonly property var th: root._light ? thLight : thDark

    // 收起条/最小圆：radius 就是 height/2；与 IslandSurface 的 n=2 同形，
    // 不值得为一条纯色胶囊拉 Canvas + 扫光两个组件。
    Rectangle {
        id: shell
        anchors.centerIn: parent
        width: parent.width
        height: parent.height
        radius: height / 2
        color: root.th.idleBg
    }

    IslandIdleFace {
        objectName: "islandIdleFace"   // 与完整根同名：测试口 /history 一类探针不区分根
        anchors.fill: parent
        th: root.th
        idle: true
        bridgeRef: root.bridgeRef
        shellRadius: shell.radius
        shellWidth: shell.width
        miniRequested: root._minimized
        unread: root.bridgeRef ? (root.bridgeRef.historyUnreadCount || 0) : 0
        className: root.bridgeRef ? (root.bridgeRef.className || "") : ""
        onTapped: {
            if (root._minimized) {
                if (typeof islandCapsule !== "undefined" && islandCapsule) islandCapsule.restore()
                return
            }
            if (root.bridgeRef && root.bridgeRef.requestExpand) root.bridgeRef.requestExpand(false)
        }
        // 铃铛历史/批注面只存在于完整根：升级后直接开面，别让第一次点击“看起来没反应”。
        onHistoryTapped: if (root.bridgeRef && root.bridgeRef.ensureFullUi) root.bridgeRef.ensureFullUi("history")
        onAnnotatePicked: if (root.bridgeRef && root.bridgeRef.ensureFullUi) root.bridgeRef.ensureFullUi("annotate")
        onSlotPicked: (id) => {
            var ps = typeof panelSource !== "undefined" && panelSource
            var opened = false
            if (ps && id === 7 && ps.openTimetableHub) opened = ps.openTimetableHub()
            if (ps && (id === 10 || id === 8 || id === 9) && ps.openHome) opened = ps.openHome()
            if (opened) return
            if (root.bridgeRef && root.bridgeRef.requestExpand) root.bridgeRef.requestExpand(false)
        }
        onSlotLongPressed: (id) => {
            if (typeof panelSource !== "undefined" && panelSource && panelSource.openEditor)
                panelSource.openEditor(id)
        }
    }
}
