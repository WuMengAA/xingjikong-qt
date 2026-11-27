import QtQuick

// 灵动岛启动淡入：只跑首帧，之后交回 IslandIdleFace 的 160ms 切换动效。
// 开关读 panelSource.startupAnimation()（C++ 落 QSettings），关掉即直出。
Item {
    id: boot
    property Item target
    readonly property bool _on: (typeof panelSource !== "undefined" && panelSource && panelSource.startupAnimation)
                                ? panelSource.startupAnimation() : false

    Component.onCompleted: {
        if (!target || !target.idle || !_on) return
        target.intro = 0
        anim.start()
    }

    NumberAnimation {
        id: anim
        target: boot.target
        property: "intro"
        from: 0
        to: 1
        duration: boot.target && boot.target.th ? boot.target.th.durMid : 200
        easing.type: Easing.OutCubic
    }
}
