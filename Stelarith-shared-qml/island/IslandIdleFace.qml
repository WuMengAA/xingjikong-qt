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
    // 2026-12-16（用户「灵动岛宽度为什么不能自动调整」的**真根因**）：旧判据是绝对像素
    // `(shellWidth - 460)/200` ⇒ 壳一旦窄于 460，身份/组件槽/右侧图标整片被抹成中心一个点。
    // C++ 里那个「680 死下限」不是设计需求，而是给这条阈值打的补丁：谁按内容算出窄条，
    // QML 就把内容藏光，屏幕上只剩一根空壳。改成**相对判据**（壳宽 ÷ 窗口宽），
    // 与绝对宽度无关 ⇒ 展开动画观感原样保留，窄条也能真正显示内容。
    readonly property real _fill: face.width > 0 ? face.shellWidth / face.width : 1
    readonly property real _contentOpacity: face.miniRequested ? 1
                                                              : Math.max(0, Math.min(1, (face._fill - 0.72) / 0.24))
    // 启动首帧正圆；bridgeRef 供 BootAnim 等 C++ show 后的 bridge.sync()。
    property bool bootOrb: false; property bool bootMorph: false
    property var bridgeRef: null; property real shellRadius: 0
    /** 壳的实际宽度（窗口几何由 C++ 逐帧驱动）。文字淡入必须跟**壳宽**走，
     *  不能跟 face.width（窗口宽）走 —— 否则窗口已到 300px、壳还被旧 420ms
     *  缓动拖在 80px，文字先出现却没有壳接着，就是"字跑得比圆快、字被切"。 */
    property real shellWidth: 0

    // 1s 重取：秒针够准，又不至于让整条 Row 每秒重排两次。
    // 2026-12-16 修：最小化胶囊态（miniRequested）下也必须取数 —— 此前 running 带
    // !miniRequested，迷你态 _auto 恒空，_slotsNow 过滤后成空数组 ⇒ 胶囊显示
    // 「组件已全部关闭 · 长按岛可重新开启」而不是应显示的时钟槽。
    // 收起态只播时钟，不必每秒重建：迷你态改成进入时取一次（onMiniRequestedChanged）。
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
        readonly property int _gap: 6
        // ── 槽宽：按 C++ 下发的 needPx 归一化加权（2026-12-16 收口）────────────
        // needPx = slotNeedPx()，已含「组件缩放 scale」+「宽度档 narrow/auto/wide」
        // +「fixedW 钉死」，与整条窗口宽同源（barIdleWidthFor 用的就是它）。
        // 2026-12-13 曾退回纯等分，因为那时把 needPx 当**绝对宽度**用，度量差几十像素
        // 就把第 3、4 槽推出槽区被 clip。这里不犯同一个错：**先扣每槽保底 24px，
        // 剩余空间按权重比例分，最后一槽吸收取整余量** ⇒ Σ宽 恒等于可用宽，
        // 数学上不可能越界；而「内容多的槽更宽、调大缩放真的变宽」才成立。
        readonly property real _avail: Math.max(_n * 20, width - Math.max(0, _n - 1) * _gap)
        readonly property var _w: {
            if (_n <= 0) return []
            const needs = []
            let sum = 0
            for (let i = 0; i < face._slotsNow.length; ++i) {
                const v = Math.max(24, Number(face._slotsNow[i].needPx) || 100)
                needs.push(v)
                sum += v
            }
            if (sum <= 0) sum = 1
            const out = []
            if (sum <= _avail) {
                // 装得下：显示多少给多少，剩余空间均摊（留呼吸，不再压窄任何一槽）。
                const extra = Math.floor((_avail - sum) / _n)
                for (let i = 0; i < _n; ++i) out.push(needs[i] + extra)
                out[_n - 1] += _avail - sum - extra * _n
            } else {
                // 装不下：先给每槽 24px 保底，剩余按权重比例分，末槽吸收取整余量。
                const base = Math.min(24, Math.floor(_avail / _n))
                const rest = Math.max(0, _avail - base * _n)
                let used = 0
                for (let i = 0; i < _n; ++i) {
                    const w = (i === _n - 1) ? (_avail - used)
                                             : Math.max(20, base + Math.floor(rest * needs[i] / sum))
                    out.push(w)
                    used += w
                }
            }
            return out
        }
        function _xOf(i) {
            let p = 0
            for (let j = 0; j < i; ++j) p += _wOf(j) + _gap
            return p
        }
        function _wOf(i) {
            if (i < 0 || i >= _n) return 0
            return Math.max(20, _w[i])
        }

        // 2026-12-13 三次修正：Row 隐式布局在轻量根里表现不稳（槽总宽会超出分配宽、
        // 溢出到右侧按钮区并压在它们上面）。改成**手动定位**：每个槽 width 显式取
        // _wOf 的结果，x 由前序槽宽累加，槽区一个像素都不许越界。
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

        // 四槽全关（合法状态）：纯身份条，不塞提示文案。
        // 2026-12-16 删掉原来那句「组件已全部关闭 / 长按岛可重新开启」——
        // 长按只挂在 IslandIdleSlot 上，全关时槽数为 0，根本没有可长按的东西，
        // 那句话是不可执行的纸面承诺（用户点单「为什么只有纸面功能」）。
        // 怎么再开：面板「组件」页的开关，说明写在那里（空间够、且真的能点）。
        // 宽度不足 200 时也一律不画，避免又出现截断残字（历史上出现过「部关闭·长按岛可」）。
    }
}


