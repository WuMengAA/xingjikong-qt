import QtQuick 2.15

// 通知入场时序（2026-11-27）
//
// 铃铛摇晃 → 左移到默认位 → 类型标签从右侧淡入 → 标题延时出现 →
// 250ms 后详情/时间淡入并把卡片轻微放大。时间轴用 ParallelAnimation 的
// 子 Sequential 各自排绝对时刻；业务判断全在 C++，这里只播视觉。
ParallelAnimation {
    id: intro

    property var panel: null
    property var bell: null
    // 2026-11-28：通知卡不再"先空白壳、2 秒后补字"。
    // 旧时序只让整卡淡入 160ms，却把标题压到 2000ms、详情 2250ms 才出现，
    // 实测就是「一张黑卡只有铃铛，两秒后文字突然蹦出来」，且窗口从收起条长成卡片
    // 的 420ms 里只剩一块没有内容的灰板。改为整卡一次成型：文字随首帧一起在。
    property int titleDelay: 0
    property int detailDelay: 120

    SequentialAnimation {
        NumberAnimation {
            target: intro.panel
            property: "introCardOpacity"
            from: 0.82; to: 1; duration: 140
        }
    }

    SequentialAnimation {
        loops: 2
        NumberAnimation { target: intro.bell; property: "rotation"; from: 0; to: -12; duration: 80; easing.type: Easing.InOutSine }
        NumberAnimation { target: intro.bell; property: "rotation"; from: -12; to: 10; duration: 100; easing.type: Easing.InOutSine }
        NumberAnimation { target: intro.bell; property: "rotation"; from: 10; to: -8; duration: 100; easing.type: Easing.InOutSine }
        NumberAnimation { target: intro.bell; property: "rotation"; from: -8; to: 0; duration: 90; easing.type: Easing.InOutSine }
    }
}
