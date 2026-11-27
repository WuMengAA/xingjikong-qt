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
    property int titleDelay: 2000
    property int detailDelay: titleDelay + 250

    SequentialAnimation {
        NumberAnimation {
            target: intro.panel
            property: "introCardOpacity"
            from: 0; to: 1; duration: 160
        }
    }

    SequentialAnimation {
        NumberAnimation { target: intro.bell; property: "rotation"; from: 0; to: -12; duration: 80; easing.type: Easing.InOutSine }
        NumberAnimation { target: intro.bell; property: "rotation"; from: -12; to: 10; duration: 100; easing.type: Easing.InOutSine }
        NumberAnimation { target: intro.bell; property: "rotation"; from: 10; to: -8; duration: 100; easing.type: Easing.InOutSine }
        NumberAnimation { target: intro.bell; property: "rotation"; from: -8; to: 0; duration: 90; easing.type: Easing.InOutSine }
        NumberAnimation {
            target: intro.panel
            property: "introX"
            from: 78; to: 12; duration: 260; easing.type: Easing.OutCubic
        }
    }

    SequentialAnimation {
        PauseAnimation { duration: 650 }
        NumberAnimation { target: intro.panel; property: "introTagOpacity"; from: 0; to: 1; duration: 300 }
        NumberAnimation {
            target: intro.panel
            property: "introTagOffset"
            from: 22; to: 0; duration: 300; easing.type: Easing.OutCubic
        }
    }

    SequentialAnimation {
        PauseAnimation { duration: intro.titleDelay }
        NumberAnimation { target: intro.panel; property: "introTitleOpacity"; from: 0; to: 1; duration: 220 }
        NumberAnimation {
            target: intro.panel
            property: "introTitleOffset"
            from: 6; to: 0; duration: 220; easing.type: Easing.OutCubic
        }
    }

    SequentialAnimation {
        PauseAnimation { duration: intro.detailDelay }
        ParallelAnimation {
            NumberAnimation { target: intro.panel; property: "introDetailOpacity"; from: 0; to: 1; duration: 200 }
            NumberAnimation {
                target: intro.panel
                property: "introScale"
                from: 0.96; to: 1; duration: 250; easing.type: Easing.OutCubic
            }
        }
    }
}
