import QtQuick
// 状态栏启动扫光（2026-11-28 用户裁决）。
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
    // 启动动画按 QML 引擎挂载周期只播一次（2026-12-18）：新建引擎（冷启动/卸载重建）
    // 才 claim 成功；同引擎内轻量根/完整根切换、通知、最小态刷新一律不重播。
    readonly property bool _on: (typeof panelSource !== "undefined" && panelSource && panelSource.claimStartupAnimation)
                                ? panelSource.claimStartupAnimation()
                                : ((typeof panelSource !== "undefined" && panelSource && panelSource.startupAnimation)
                                   ? panelSource.startupAnimation() : false)
    // 启动序列必须等岛真正 show 出来再跑。QML 在预热阶段就构造完成，
    // QQuickWidget 的内部窗口一直是 visible，不能用 Window.visible 判断；
    // C++ enterIdle 在 show() 之后会 bridge.sync() → changed，拿这个当“已经上屏”。
    readonly property var _bridge: target ? target.bridgeRef : null
    // 启动遮罩至少跑满两轮（每轮 760ms）；面板预热实测约 2.5s，旧版无标记时按 4.2s 兜底。
    readonly property int _minMs: 1200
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
    property bool _started: false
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
        radius: boot.target && boot.target.shellRadius > 0
                ? boot.target.shellRadius
                : (boot.target && boot.target.height > 0 ? Math.min(18, boot.target.height / 2) : 18)
        Behavior on radius { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
        // 必须不透明：启动阶段不能让下层时钟/班级名透出来（主题 bg 带 alpha）。
        color: boot.target && boot.target.th
               ? Qt.rgba(boot.target.th.bg.r, boot.target.th.bg.g, boot.target.th.bg.b, 1)
               : "#1A1A1C"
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
    // 启动圆不等 bridge 的 idle：bridge 首次 sync 可能晚于窗口上屏，等它会漏掉圆。
    function _arm() {
        if (!target || !_on || _done) return
        if (!_active) {
            _active = true
            if (target.bootOrb !== undefined) target.bootOrb = true
            if (target.bootMorph !== undefined) target.bootMorph = true
        }
    }
    function _begin() {
        if (!target || !_on || _done || _started) return
        _arm()
        _started = true
        _dataReady = _panelReadyNow()
        _elapsed = 2000
        orbOpen.start()
        tick.start()
        maxTimer.start()
    }
    Component.onCompleted: {
        if (!target || !_on) return
        _arm()
        if (_bridge === null || _bridge === undefined) startSoon.start()
        else bridgeWait.start()
    }
    Connections {
        target: boot._bridge
        ignoreUnknownSignals: true
        function onChanged() {
            if (boot._started || boot._done) return
            if (!bridgeWait.running) bridgeWait.start()
        }
    }
    Timer {
        id: startSoon
        interval: 30
        repeat: false
        onTriggered: boot._begin()
    }
    // bridge 首次 sync / 进入 idle 后 600ms 再展开；启动总时长压到 3s 内，不再让圆干等。
    Timer {
        id: bridgeWait
        interval: 600
        repeat: false
        onTriggered: boot._begin()
    }
    Timer {
        id: orbOpen
        interval: 120
        repeat: false
        onTriggered: {
            if (!boot._active || boot._done) return
            if (boot.target && boot.target.bootOrb !== undefined) boot.target.bootOrb = false
            morphDone.start()
            sweep.fire()
        }
    }
    Timer {
        id: morphDone
        interval: 420
        repeat: false
        onTriggered: if (boot.target && boot.target.bootMorph !== undefined) boot.target.bootMorph = false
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
        startSoon.stop()
        bridgeWait.stop()
        orbOpen.stop()
        morphDone.stop()
        if (target && target.bootOrb !== undefined) target.bootOrb = false
        if (target && target.bootMorph !== undefined) target.bootMorph = false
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
        duration: 180
        easing.type: Easing.OutCubic
        onFinished: boot._active = false
    }
}
