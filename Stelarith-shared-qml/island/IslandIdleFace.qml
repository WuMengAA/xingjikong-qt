import QtQuick 2.15
import "."

// 灵动岛 · 顶部菜单栏面部（macOS 菜单栏风格 · 2026-11-04 组件化重写）
// 左身份｜中组件槽（C++ 定序）｜右铃铛/未读/收起；槽点开、长按编辑；依赖一律显式 property。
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
    // 2026-12-13 用户点单（三次纠偏）：收起态**只保留时钟槽**（C++ 下发里 isClock 的那一个），
    // 不是「最左一个」—— 上一版取 _allSlots[0] 拿到的是科目槽「自物地」，用户明确指出
    // 「是时钟显示，不是课表」。
    readonly property var _allSlots: face.slots.length > 0 ? face.slots : face._auto
    // 2026-12-13 第四刀（对标 ClassIsland MiniInfoProvider）：收起态显示哪些槽，由
    // IslandBarModel 的 `island/barMini` 决定（默认只时钟）。QML 不判断，只按 C++ 给的
    // id 列表过滤已下发槽序；列表为空（极端坏数据）才回落"第一个 isClock"。
    property var miniIds: []
    function refreshMiniIds() {
        if (typeof panelSource !== "undefined" && panelSource && panelSource.miniSlotIds)
            face.miniIds = panelSource.miniSlotIds()
    }
    Component.onCompleted: refreshMiniIds()
    onMiniRequestedChanged: { if (miniRequested) refreshMiniIds() }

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
    // 最小化胶囊态：几何由 C++ 收到 112×26，本件按自身宽度决定是否退紧凑（不动 island_bridge.h）。
    // 2026-12-13：旧的 `_mini`（按宽度<200 猜）是死属性，已删除；收起判据统一用 miniRequested。
    // 文字只在壳宽接近完整条时才出现：460px 起步、200px 走完（完整条 680）。
    // 这样圆 → 条的过程中先看到壳长到近乎完整，再看到文字淡入，不会出现
    // "字先蹦出来、壳还没跟上"的裁切/错位。
    property bool miniRequested: false
    readonly property real _shapeWidth: face.shellWidth > 0 ? face.shellWidth : face.width
    // 2026-12-13 用户点单（三次纠偏）：收起态不是「清空」，是**功能选择性隐藏**——
    // 图标（铃铛/工具/设置）必须留着，否则「图标不显示我怎么看」；槽只留时钟，
    // 左侧 logo + 班级隐去。整条仍与常态同宽（几何由 C++ 保持同宽、只收高度）。
    readonly property real _contentOpacity: face.miniRequested ? 1
                                                              : Math.max(0, Math.min(1, (face._shapeWidth - 460) / 200))
    // 启动首帧正圆；bridgeRef 供 BootAnim 等 C++ show 后的 bridge.sync()。
    property bool bootOrb: false; property bool bootMorph: false
    property var bridgeRef: null; property real shellRadius: 0
    /** 壳的实际宽度（窗口几何由 C++ 逐帧驱动）。文字淡入必须跟**壳宽**走，
     *  不能跟 face.width（窗口宽）走 —— 否则窗口已到 300px、壳还被旧 420ms
     *  缓动拖在 80px，文字先出现却没有壳接着，就是"字跑得比圆快、字被切"。 */
    property real shellWidth: 0

    // 1s 重取：秒针够准，又不至于让整条 Row 每秒重排两次。
    // 2026-12-13 用户点单「不显示的内容别继续算」：收起态（精简条只有时钟）停掉这条
    // 取数 —— barSlots() 会重建四槽 QVariantList，收起态一个槽都不画，再算就是纯浪费。
    Timer {
        interval: 1000; repeat: true; running: face.idle && !face.miniRequested; triggeredOnStart: true
        onTriggered: if (typeof panelSource !== "undefined" && panelSource && panelSource.barSlots)
                         face._auto = panelSource.barSlots()
    }
    // ⚠️ 取数放本件而非 IslandRoot：那边 3220 行已顶门禁线（§10.2 职能文件）。

    signal tapped()
    signal historyTapped()   // m08955：铃铛专属历史入口；整条 tapped() 留给打开灵动岛
    signal slotPicked(int id)
    signal slotLongPressed(int id)
    signal annotatePicked()
    signal toolsPicked()     // 2026-12-13：工具面（sliders 按钮），音量/通知等小工具

    // 启动圆要先于 bridge 的 idle 同步上屏：此时父件按 idle 会隐藏，必须让 bootOrb 把脸抬起来。
    visible: face.idle || face.bootOrb
    property real intro: 1
    opacity: (face.idle ? 1 : 0) * face.intro
    Behavior on opacity { enabled: face.intro >= 1; NumberAnimation { duration: face.th ? face.th.durShort : 160 } }
    // 启动动画只在首帧跑一次；关掉即直出（IslandBootAnim）。
    IslandBootAnim { target: face }

    // 整条可点（空白区）—— 组件槽自己会先抢到点击，见下方槽的 TapHandler
    MouseArea {
        objectName: "idleBarMA"
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        onClicked: Qt.callLater(face.tapped)
    }

    // 最小态 = 一个圆：启动/过渡期只留中心小点（收起态由时钟槽接管，不再另画 HH:mm）。
    Rectangle { visible: face._contentOpacity < 0.99; z: 101; anchors.centerIn: parent; width: 7; height: 7; radius: 3.5
                opacity: 1 - face._contentOpacity
                Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                color: face.th ? face.th.fg : "#E8E8EA" }

    // ── 左：应用标识 + 班级名（收起态隐去：用户要「收起态不显示内容图标、班级」）──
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

    // ── 右：铃铛 + 工具(sliders) + 设置 ────────────────────
    // 2026-12-13：右行连 Row 带 anchors 链全拆，改成**显式 x 绑定**。
    // 两轮实机验证证明：只要依赖 Row 的隐式宽或 anchors.left 链，三颗按钮在轻量根里
    // 就塌成 0 宽（岛右侧永远空白）；直接按 face.width 算 x 最笨也最稳。
    // 2026-12-13 用户点单「组件这么小、空间全浪费了，相同体积对比 ClassIsland」：
    // 收起态把三颗按钮放大到 24、间距收到 6、内边距 12，槽区余量全给时钟；
    // 常态维持 18/10/14（常态四槽要宽度，按钮不能胖）。
    readonly property bool _miniBar: face.miniRequested
    readonly property real _btnW: _miniBar ? 24 : 18
    readonly property real _btnGap: _miniBar ? 6 : 10
    readonly property real _btnPad: _miniBar ? 12 : 14
    // 2026-12-13 诊断已收口（尺寸结论：face 936、slotW 636、bell.x 848 均正常）。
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

    // ── 中：组件槽（2026-11-07 去掉横滑）────────────────────────
    // 用户报「不可能上课有人滑动组件来看没显示到的」⇒ 按槽数均分可用宽度、每槽自带 elide
    // （IslandIdleSlot.maxWidth），任何屏宽下所有已启用槽都在视野内。下限 56 = 再窄只剩图标。
    Item {
        id: slotArea
        visible: face._contentOpacity > 0.01
        enabled: face._contentOpacity > 0.5
        opacity: face._contentOpacity
        Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
        // 2026-12-13 二次修正：leftRow.width 在轻量根首帧可能还是 0（Row 的 implicitWidth
        // 依赖子项布局，求值有先后），曾把槽区起点算到 28、右界顶到 W-98 —— 日期槽就压在
        // 铃铛/工具/设置三颗按钮上，实机看是「右侧永远空白」。这里给左区一个下限常量 176
        // （星标 16 + 8 + 「星集控」39 + 8 + 身份 chip 105），真实宽度更大时取真实值。
        readonly property real _leftW: face.miniRequested ? 0 : Math.max(leftRow.width, 176)
        // 收起态内边距收到 12，右界按实际三钮占用算（硬编码 96 在迷你按钮放大后会少算）。
        readonly property real _padL: face.miniRequested ? 12 : 14
        readonly property real _btnUsed: face._btnPad + face._btnW * 3 + face._btnGap * 2
        x: _padL + _leftW + _padL
        width: Math.max(0, face.width - _padL - _leftW - _padL - _btnUsed - 6)
        y: 0
        height: parent.height
        clip: true
        readonly property int _n: face._slotsNow.length
        // 2026-11-17「组件支持宽度调整」：不再按槽数均分，改为按 C++ 下发的
        // needPx（内容像素预算，已含宽度调参档）加权分配。宽组件拿得多、窄组件拿得少，
        // 「周二…」这类截断就是先前均分把日期槽挤窄造成的。总和守恒，不下溢、不越界。
        readonly property real _rawAvail: width - Math.max(0, _n - 1) * 6
        readonly property real _needSum: {
            let s = 0
            for (let i = 0; i < face._slotsNow.length; ++i)
                s += Math.max(24, Number(face._slotsNow[i].needPx) || 100)
            return s > 0 ? s : 1
        }
        function _widthFor(need) {
            if (_n <= 0) return width
            // 2026-12-13 收口：不再按 needPx 加权 —— 实机证明 C++ 的度量口径与 QML 真实排版
            // 之间始终有几像素到几十像素的差，加权后第 3、4 槽被推到槽区外，被 clip 吃掉
            // （用户报「课程显示不全」的最终形态）。改为**等分**：n 槽均摊可用宽，
            // 每槽自带 elide；159px 已够「周日·15周 12/13」和「距离上课 14:51」。
            const eq = Math.floor((width - Math.max(0, _n - 1) * 6) / Math.max(1, _n))
            return Math.max(20, eq)
        }
        // 绝对不许越界：单槽宽再被「剩余空间」夹一次，x 由前序槽宽累加。
        function _xOf(i) {
            let p = 0
            for (let j = 0; j < i; ++j) p += _wOf(j) + 6
            return p
        }
        function _wOf(i) {
            if (i >= _n) return 0
            // 2026-12-15：课表槽（id 7）先按内容拿宽，余量再等分给其它槽。
            // 纯等分时 13 节只分到 ~182px，末尾「地语·」被 elide 吃掉（用户报「显示不全」）；
            // 它是唯一「内容宽度可预期且必须完整」的槽，先给它不算破规矩。
            // 上限 62% 槽区宽：再宽就把时钟/倒计时压到只剩图标。
            if (_ttIdx >= 0 && _ttWant > 0) {
                const rest = Math.max(0, width - _ttWant - Math.max(0, _n - 1) * 6)
                const otherW = (_n - 1) > 0 ? rest / (_n - 1) : 0
                const want = (i === _ttIdx) ? _ttWant : otherW
                const room = width - _xOf(i) - 2
                return Math.max(20, Math.min(want, Math.max(20, room)))
            }
            const base = _widthFor(0)
            const room = width - _xOf(i) - 2
            return Math.max(20, Math.min(base, Math.max(20, room)))
        }
        readonly property int _ttIdx: {
            for (let i = 0; i < face._slotsNow.length; ++i)
                if (Number(face._slotsNow[i].id) === 7) return i
            return -1
        }
        readonly property real _ttWant: {
            if (_ttIdx < 0) return 0
            const s = String(face._slotsNow[_ttIdx].text || "")
            if (s.length === 0) return 0
            // 15px/字（13px 中文字实际 advance）+ 34（左右内边距与图标），封顶槽区 62%
            return Math.min(width * 0.62, s.length * 15 + 34)
        }

        // 2026-12-13 三次修正：Row 隐式布局在轻量根里表现不稳（槽总宽会超出分配宽、
        // 溢出到右侧按钮区并压在它们上面）。改成**手动定位**：每个槽 width 显式取
        // _widthFor 的结果，x 由前序槽宽累加，槽区一个像素都不许越界。
        Item {
            id: slotRow
            width: slotArea.width
            height: slotArea.height
            anchors.verticalCenter: parent.verticalCenter

            Repeater {
                model: face._slotsNow
                delegate: IslandIdleSlot {
                    required property var modelData
                    required property int index
                    th: face.th; faceId: modelData.id !== undefined ? modelData.id : -1
                    icon: modelData.icon || ""; text: modelData.text || ""; sub: modelData.sub || ""
                    accent: modelData.accent === true; wide: modelData.wide === true
                    isClock: modelData.isClock === true
                    slotProps: modelData.props || ({})
                    scalePercent: modelData.scale !== undefined ? modelData.scale : 100
                    maxWidth: slotArea._wOf(index)
                    width: slotArea._wOf(index)
                    x: slotArea._xOf(index)
                    y: (slotArea.height - height) / 2
                    progress: modelData.progress !== undefined ? modelData.progress : -1; blocks: modelData.blocks || []; remain: modelData.remain || ""
                    onPicked: (id) => Qt.callLater(face.slotPicked, id)
                    onLongPressed: (id) => Qt.callLater(face.slotLongPressed, id)
                }
            }
        }

        // 四槽全关（合法状态）：留一句空态提示，别让老师以为 UI 坏了。
        Text {
            visible: slotArea._n === 0; anchors.centerIn: parent
            text: "组件已全部关闭 · 长按岛可重新开启"
            color: face.th ? face.th.sub : "#C8C8C8"
            font.pixelSize: face.th ? face.th.fsNote : 12
        }
    }
}


