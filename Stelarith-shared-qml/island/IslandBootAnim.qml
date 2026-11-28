import QtQuick

// 灵动岛启动扫光（2026-11-28 用户裁决）。
//
// 语义不是「首帧淡入 200ms」，而是启动遮罩：
//   ① 岛一出现就先盖住内容，自左到右循环扫光 —— 即便数据/组件还没加载；
//   ② 等面板预热完成（panelSource.panelReady()）并至少跑满两轮，才开始收遮罩；
//      旧版 exe 还没有这个标记，按面板预热实测窗口 4.2s 兜底放行。
//   ③ 遮罩淡出后露出正常岛界面。最长 6s 兜底，绝不无限挡。
//
// 开关仍读 panelSource.startupAnimation()；关掉即完全不遮，直出界面。
// 只画、不接鼠标；z 高于面部内容。
Item {
    id: boot
    property Item target

    readonly property bool _on: (typeof panelSource !== "undefined" && panelSource && panelSource.startupAnimation)
                                ? panelSource.startupAnimation() : false

    // 启动遮罩至少跑满两轮（每轮 760ms）；面板预热实测约 2.5s，旧版无标记时按 4.2s 兜底。
    readonly property int _minMs: 1600
    readonly property int _fallbackReadyMs: 4200
    readonly property int _maxMs: 6000

    // 面板预热完成：新版 exe 由 panelSource.panelReady() 给真信号；
    // 旧版 exe 没这个方法，按实测窗口兜到 4.2s，不能无限等。
    function _panelReadyNow() {
        if (typeof panelSource === "undefined" || !panelSource) return true
        if (typeof panelSource.panelReady !== "function") return _elapsed >= _fallbackReadyMs
        return panelSource.panelReady() === true
    }

    property bool _active: false
    property bool _done: false
    property bool _dataReady: false
    property int  _elapsed: 0

    anchors.fill: parent
    visible: _active
    z: 100

    // 遮住真实内容：启动阶段只让扫光可见。
    Rectangle {
        id: backdrop
        anchors.fill: parent
        radius: boot.target && boot.target.height > 0
                ? Math.min(18, boot.target.height / 2) : 18
        color: boot.target && boot.target.th ? boot.target.th.bg : "#1A1A1C"
    }

    IslandSweep {
        id: sweep
        anchors.fill: parent
        radius: backdrop.radius
        th: boot.target ? boot.target.th : null
        loading: true
        repeat: true
        active: false
        highlight: boot.target && boot.target.th && boot.target.th.light ? "#33000000" : "#33FFFFFF"
        lineColor: boot.target && boot.target.th && boot.target.th.light ? "#99000000" : "#99FFFFFF"
    }

    Component.onCompleted: {
        if (!target || !target.idle || !_on) return
        _active = true
        _dataReady = _panelReadyNow()
        _elapsed = 0
        sweep.fire()
        tick.start()
        maxTimer.start()
    }

    Timer {
        id: tick
        interval: 100
        repeat: true
        onTriggered: boot._tick()
    }

    Timer {
        id: maxTimer
        interval: boot._maxMs
        repeat: false
        onTriggered: boot._finish(true)
    }

    function _tick() {
        if (!_active || _done) return
        _elapsed += 100
        _dataReady = _panelReadyNow()
        // 岛被通知顶掉/切走时立即收遮罩，别让扫光盖住真实业务。
        if (target && !target.idle) { _finish(true); return }
        if (_dataReady && _elapsed >= _minMs) _finish(false)
    }

    function _finish(immediate) {
        if (_done) return
        _done = true
        tick.stop()
        maxTimer.stop()
        sweep.stop()
        if (immediate) {
            _active = false
            return
        }
        reveal.start()
    }

    NumberAnimation {
        id: reveal
        target: boot
        property: "opacity"
        from: 1
        to: 0
        duration: 220
        easing.type: Easing.OutCubic
        onFinished: boot._active = false
    }
}
