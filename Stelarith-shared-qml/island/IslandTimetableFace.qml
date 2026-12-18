import QtQuick 2.15
import "."

// 状态栏 · 组件面板「今日课表」（2026-11-11 · 第十三批：退化为薄包装）
//
// 横向简称条 + 表头 + 选班入口 + 时段进度条全部集中到 IslandCourseCard.qml；
// 本文件只做两件独有接线：① info ← host.info ② 把隐式作用域的 panelSource
// 显式注入成 hub（选班是 C++ 桥，不是本组件的业务判断，§10.9）。
// 保住 IslandPanelFace.qml:51 的既有实例化契约不动。
Item {
    id: face
    property var th: null
    property var info: ({})

    IslandCourseCard {
        anchors.fill: parent
        th: face.th
        info: face.info
        mode: "strip"
        showPick: true
        hub: (typeof panelSource !== "undefined" && panelSource
              && panelSource.openTimetableHub) ? panelSource : null
        headText: face.info.title || "今日课表"
        emptyText: "今天没有课"
    }
}
