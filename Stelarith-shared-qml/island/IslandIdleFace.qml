import QtQuick 2.15
import "."

// 状态栏 · 顶部菜单栏面部：左身份｜中组件槽（拆到 IslandIdleSlots）｜右铃铛/工具/设置。
Item {
    id: face

    // ── 接口 ──────────────────────────────────────────────
    property var  th: null
    property bool idle: true
    property int  unread: 0
    property string className: ""   // 班级显示名（island 右侧）
    /** 组件槽：默认本件自取（见 _slotsNow），外部喂则优先。
     *  [{id,icon,text,sub,accent,wide}] — 隐藏哪个由 C++ 决策，QML 不过滤（§10.9）。 */
    property var slots: []
    /** 自取结果。**必须自己持有一个 property**：Q_INVOKABLE 返回值不是可观察属性，
     *  不落地就读不到变化 —— 时钟/课表/倒计时都要逐秒走字（2026-11-03 踩过：只截到静态图）。 */
    property var _auto: []
    // 收起态只保留 isClock 槽（2026-12-13 用户纠偏：不是「最左一个」的科目槽）。
    readonly property var _allSlots: face.slots.length > 0 ? face.slots : face._auto
    // 收起态显示哪些槽由 C++ island/barMini 决定；QML 只按 id 过滤，不判断（§10.9）。
    property var miniIds: []
    function refreshMiniIds() {
        if (typeof panelSource !== "undefined" && panelSource && panelSource.miniSlotIds)
            face.miniIds = panelSource.miniSlotIds()
    }
    function refreshSlots() {
        if (typeof panelSource !== "undefined" && panelSource && panelSource.barSlots)
            face._auto = panelSource.barSlots()
    }
    Component.onCompleted: { refreshMiniIds(); refreshSlots() }
    onMiniRequestedChanged: { if (miniRequested) { refreshMiniIds(); refreshSlots() } }

    readonly property var _slotsNow: {
        if (!face.miniRequested) return _allSlots
        const ids = face.miniIds
        if (!ids || ids.length === 0) {
            for (let i = 0; i < _allSlots.length; ++i) {
                var s0 = _allSlots[i]
                if (s0 && (s0.isClock === true || s0.kind === "clock")) return [s0]
            }
            return []
        }
        var out = []
        for (let i = 0; i < _allSlots.length; ++i) {
            var s = _allSlots[i]
            if (s && ids.indexOf(s.id) >= 0) out.push(s)
        }
        return out
    }
    // 收起判据统一用 miniRequested（旧的按宽度猜已删）；文字随壳宽淡入，避免字跑得比壳快。
    property bool miniRequested: false
    readonly property real _shapeWidth: face.shellWidth > 0 ? face.shellWidth : face.width
    // 2026-12-13 用户点单（三次纠偏）：收起态不是「清空」，是**功能选择性隐藏**——
    // 图标（铃铛/工具/设置）必须留着，否则「图标不显示我怎么看」；槽只留时钟，
    // 左侧 logo + 班级隐去。整条仍与常态同宽（几何由 C++ 保持同宽、只收高度）。
    // 2026-12-16 真根因：旧绝对阈值 (shellWidth-460)/200 把窄条内容抹成一点；改相对判据 _fill。
    readonly property real _fill: face.width > 0 ? face.shellWidth / face.width : 1
    readonly property real _contentOpacity: face.miniRequested ? 1
                                                              : Math.max(0, Math.min(1, (face._fill - 0.72) / 0.24))
    // 启动首帧正圆；bridgeRef 供 BootAnim 等 C++ show 后的 bridge.sync()。
    property bool bootOrb: false; property bool bootMorph: false
    property var bridgeRef: null; property real shellRadius: 0
    /** 壳宽由 C++ 逐帧驱动；文字淡入跟壳宽而非窗口宽，避免字跑得比壳快被切。 */
    property real shellWidth: 0

    // 1s 重取：正常与收起态都要刷新 miniIds/槽数据，否则收起着再添加组件或天气更新不会上条。
    Timer {
        interval: 1000; repeat: true; running: face.idle; triggeredOnStart: true
        onTriggered: {
            face.refreshMiniIds()
            if (typeof panelSource !== "undefined" && panelSource && panelSource.barSlots)
                face._auto = panelSource.barSlots()
        }
    }

    signal tapped()
    signal historyTapped()   // m08955：铃铛专属历史入口；整条 tapped() 留给打开状态栏
    signal slotPicked(int id)
    signal slotLongPressed(int id)
    signal annotatePicked()
    signal toolsPicked()     // 2026-12-13：工具面（sliders 按钮），音量/通知等小工具

    // bootOrb 让启动圆先于 bridge.idle 上屏。
    visible: face.idle || face.bootOrb
    property real intro: 1
    opacity: (face.idle ? 1 : 0) * face.intro
    Behavior on opacity { enabled: face.intro >= 1; NumberAnimation { duration: face.th ? face.th.durShort : 160 } }
    IslandBootAnim { target: face }

    // 整条可点（空白区）；槽自己先抢点击。
    MouseArea {
        objectName: "idleBarMA"
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        onClicked: Qt.callLater(face.tapped)
    }

    // 启动/过渡期画中心小点；收起态的时钟由槽区接管。
    Rectangle { visible: face._contentOpacity < 0.99; z: 101; anchors.centerIn: parent; width: 7; height: 7; radius: 3.5
                opacity: 1 - face._contentOpacity
                Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                color: face.th ? face.th.fg : "#E8E8EA" }

    // ── 左：应用标识 + 班级名（收起态隐去）──
    Row {
        id: leftRow
        visible: !face.miniRequested && face._contentOpacity > 0.01
        enabled: face._contentOpacity > 0.5
        opacity: face._contentOpacity
        Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
        anchors.left: parent.left
        anchors.leftMargin: 14
        anchors.verticalCenter: parent.verticalCenter
        spacing: 8

        Image {
            width: 16; height: 16
            source: "brand/xjk-32.png"
            sourceSize: Qt.size(32, 32)
            fillMode: Image.PreserveAspectFit
            smooth: true
        }
        Text {
            height: 16; verticalAlignment: Text.AlignVCenter
            text: "星集控"
            color: face.th ? face.th.fg : "#FAFAFA"
            font.pixelSize: face.th ? face.th.fsBody : 13
            font.weight: Font.Medium
        }
        // ── 身份标签（2026-11-11 用户点单「设备名称用标签隐藏起来，点击看详情」）
        // 旧版把 className 平铺成「· N7-20091211」——未绑定时那是**设备 UID** 机器码。
        // 判据与画法全在 IslandOwnerChip 里，本处只递原始值与点击钩子。
        IslandOwnerChip {
            anchors.verticalCenter: parent.verticalCenter
            th: face.th
            raw: face.className && face.className.length > 0 ? face.className : (typeof panelSource !== "undefined" && panelSource && panelSource.className ? panelSource.className() : "")
            // 2026-11-29（用户点单）：点标签跳「接入与绑定」页，不再跳设置「关于与诊断」。
            // 旧行为保留为兜底：openBindPage 不存在时（老壳）仍走 openSettingsTab("about")。
            onTapped: if (typeof panelSource !== "undefined" && panelSource) {
                          if (panelSource.openBindPage) panelSource.openBindPage()
                          else if (panelSource.openSettingsTab) panelSource.openSettingsTab("about")
                      }
        }
    }

    // 右三钮用显式 x 绑定（Row/anchors 在轻量根会塌成 0 宽，实机踩过）；收起态放大到 24。
    readonly property bool _miniBar: face.miniRequested
    readonly property real _btnW: _miniBar ? 24 : 18
    readonly property real _btnGap: _miniBar ? 6 : 10
    readonly property real _btnPad: _miniBar ? 12 : 14
    IslandMinimizeButton {
        id: btnSettings
        th: face.th; iconName: "settings"; size: face._btnW
        z: 10  // 槽区 Row 溢出时也不许压住右侧三颗按钮（2026-12-13 实机：日期槽曾盖住它们）
        x: face.width - face._btnPad - face._btnW
        y: (face.height - height) / 2
        visible: face._contentOpacity > 0.01
        opacity: face._contentOpacity
        onClicked: if (typeof panelSource !== "undefined" && panelSource && panelSource.openSettings) panelSource.openSettings()
    }
    IslandMinimizeButton {
        id: btnTools
        th: face.th; iconName: "sliders"; size: face._btnW
        z: 10
        x: face.width - face._btnPad - face._btnW * 2 - face._btnGap
        y: (face.height - height) / 2
        visible: face._contentOpacity > 0.01
        opacity: face._contentOpacity
        onClicked: face.toolsPicked()
    }
    IslandBellButton {
        id: btnBell
        th: face.th; unread: face.unread; size: face._btnW
        z: 10
        x: face.width - face._btnPad - face._btnW * 3 - face._btnGap * 2
        y: (face.height - height) / 2
        visible: face._contentOpacity > 0.01
        opacity: face._contentOpacity
        onTapped: face.historyTapped()
    }

    // ── 中：组件槽区 → 独立件 IslandIdleSlots.qml（2026-12-16 拆，纯搬家） ──
    // 槽的 needPx 加权分宽 / 手动定位 / 点按长按转发全在 IslandIdleSlots；
    // 本件只把状态与 leftRow 实测宽度注入，信号原样上抛（IslandRoot 的接线不变）。
    IslandIdleSlots {
        anchors.fill: parent
        th: face.th
        miniRequested: face.miniRequested
        contentOpacity: face._contentOpacity
        barWidth: face.width
        barHeight: face.height
        slotsNow: face._slotsNow
        btnW: face._btnW
        btnGap: face._btnGap
        btnPad: face._btnPad
        leftW: leftRow.width
        onPicked: (id) => Qt.callLater(face.slotPicked, id)
        onLongPressed: (id) => Qt.callLater(face.slotLongPressed, id)
    }
}
