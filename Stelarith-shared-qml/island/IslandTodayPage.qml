import QtQuick 2.15
import "."

// 状态栏 · 今天看板（2026-11-11 · 第十三批：退化为薄包装）
//
// 课程列表 / 时段 / 时段下进度条已全部集中到 IslandCourseCard.qml 单一组件，
// 本文件只保留「dash → info」的接线与看板口径（headText / emptyText），
// 不再自己画任何一行课表 —— 保住 IslandRoot.qml:2874 与注册表 qmlSource 不动。
Item {
    id: f
    property var th: null
    property var dash: ({})

    IslandCourseCard {
        anchors.fill: parent
        th: f.th
        info: f.dash
        mode: "list"
        headText: "今天"
        emptyText: "今天没有课表"
    }
}
