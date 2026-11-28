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
    readonly property var _slotsNow: face.slots.length > 0 ? face.slots : face._auto
    // 最小化胶囊态：几何由 C++ 收到 112×26，本件按自身宽度决定是否退紧凑（不动 island_bridge.h）。
    readonly property bool _mini: face.width < 200 || face.bootOrb || face.bootMorph
    // 文字只在壳宽接近完整条时才出现：460px 起步、200px 走完（完整条 680）。
    // 这样圆 → 条的过程中先看到壳长到近乎完整，再看到文字淡入，不会出现
    // "字先蹦出来、壳还没跟上"的裁切/错位。
    property bool miniRequested: false
    readonly property real _shapeWidth: face.shellWidth > 0 ? face.shellWidth : face.width
    readonly property real _contentOpacity: face.miniRequested ? 0 : Math.max(0, Math.min(1, (face._shapeWidth - 460) / 200))
    // 启动首帧正圆；bridgeRef 供 BootAnim 等 C++ show 后的 bridge.sync()。
    property bool bootOrb: false; property bool bootMorph: false
    property var bridgeRef: null; property real shellRadius: 0
    /** 壳的实际宽度（窗口几何由 C++ 逐帧驱动）。文字淡入必须跟**壳宽**走，
     *  不能跟 face.width（窗口宽）走 —— 否则窗口已到 300px、壳还被旧 420ms
     *  缓动拖在 80px，文字先出现却没有壳接着，就是"字跑得比圆快、字被切"。 */
    property real shellWidth: 0

    // 1s 重取：秒针够准，又不至于让整条 Row 每秒重排两次。
    Timer {
        interval: 1000; repeat: true; running: face.idle; triggeredOnStart: true
        onTriggered: if (typeof panelSource !== "undefined" && panelSource && panelSource.barSlots)
                         face._auto = panelSource.barSlots()
    }
    // ⚠️ 取数放本件而非 IslandRoot：那边 3220 行已顶门禁线（§10.2 职能文件）。

    signal tapped()
    signal historyTapped()   // m08955：铃铛专属历史入口；整条 tapped() 留给打开灵动岛
    signal slotPicked(int id)
    signal slotLongPressed(int id)
    signal annotatePicked()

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
        onClicked: face.tapped()
    }

    // 最小态 = 一个圆：只留中心小点，不再画会被裁的时钟。
    Rectangle { visible: face._contentOpacity < 0.99; z: 101; anchors.centerIn: parent; width: 7; height: 7; radius: 3.5
                opacity: 1 - face._contentOpacity
                Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                color: face.th ? face.th.fg : "#E8E8EA" }

    // ── 左：应用标识 + 班级名 ──────────────────────────────
    Row {
        id: leftRow
        visible: face._contentOpacity > 0.01
        enabled: face._contentOpacity > 0.5
        opacity: face._contentOpacity
        Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
        anchors.left: parent.left
        anchors.leftMargin: 14
        anchors.verticalCenter: parent.verticalCenter
        spacing: 8

        Rectangle {
            width: 16; height: 16; radius: 4
            color: face.th ? face.th.fg : "#FAFAFA"
            Text {
                anchors.centerIn: parent
                text: "星"
                color: face.th ? face.th.bg : "#1E1E1E"
                font.pixelSize: 10
                font.weight: Font.DemiBold
            }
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
            onTapped: if (typeof panelSource !== "undefined" && panelSource && panelSource.openSettingsTab)
                          panelSource.openSettingsTab("about")
        }
    }

    // ── 右：铃铛 + 未读角标 + 收起最小化 ────────────────────
    Row {
        id: rightRow
        visible: face._contentOpacity > 0.01
        enabled: face._contentOpacity > 0.5
        opacity: face._contentOpacity
        Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
        anchors.right: parent.right
        anchors.rightMargin: 14
        anchors.verticalCenter: parent.verticalCenter
        spacing: 12

        Item {
            width: 16; height: 16
            anchors.verticalCenter: parent.verticalCenter

            SvgIcon {
                anchors.centerIn: parent
                name: "bell"
                tint: face.th ? face.th.sub : "#C8C8C8"
                px: 16
            }
            TapHandler { onTapped: face.historyTapped() }  // m08955：铃铛=历史，不占整条点击

            Rectangle {
                visible: face.unread > 0
                anchors.top: parent.top
                anchors.right: parent.right
                anchors.topMargin: -6
                anchors.rightMargin: -6
                width: Math.max(14, badgeTxt.implicitWidth + 6)
                height: 14; radius: 7
                color: "#E24B4A"
                Text {
                    id: badgeTxt
                    anchors.centerIn: parent
                    text: face.unread > 99 ? "99+" : String(face.unread)
                    color: "#FFFFFF"
                    font.pixelSize: 9
                    font.weight: Font.Medium
                }
            }
        }

        // 2026-11-11：箭头朝上（chevron-right -90°）；重复的 monitor 入口已删。
        // 2026-11-12：补「笔」快捷入口（批注面），与 ⋯ 弹层同一真源。
        IslandMinimizeButton {
            th: face.th
            iconName: "chevron-right"
            iconRotation: -90
            anchors.verticalCenter: parent.verticalCenter
            onClicked: if (typeof islandCapsule !== "undefined" && islandCapsule) islandCapsule.minimize()
        }
        IslandMinimizeButton { th: face.th; iconName: "pencil"; anchors.verticalCenter: parent.verticalCenter; onClicked: face.annotatePicked() }
        IslandMinimizeButton { th: face.th; iconName: "settings"; anchors.verticalCenter: parent.verticalCenter; onClicked: if (typeof panelSource !== "undefined" && panelSource && panelSource.openSettings) panelSource.openSettings() }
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
        anchors.left: leftRow.right
        anchors.right: rightRow.left
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.leftMargin: 14
        anchors.rightMargin: 12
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
            const want = _rawAvail * Math.max(24, Number(need) || 100) / _needSum
            return Math.max(56, Math.min(want, Math.max(56, _rawAvail)))
        }

        Row {
            id: slotRow
            anchors.verticalCenter: parent.verticalCenter
            spacing: 6

            Repeater {
                model: face._slotsNow
                delegate: IslandIdleSlot {
                    required property var modelData
                    th: face.th; faceId: modelData.id !== undefined ? modelData.id : -1
                    icon: modelData.icon || ""; text: modelData.text || ""; sub: modelData.sub || ""
                    accent: modelData.accent === true; wide: modelData.wide === true
                    isClock: modelData.isClock === true
                    scalePercent: modelData.scale !== undefined ? modelData.scale : 100
                    maxWidth: slotArea._widthFor(modelData.needPx); progress: modelData.progress !== undefined ? modelData.progress : -1; blocks: modelData.blocks || []; remain: modelData.remain || ""
                    anchors.verticalCenter: parent.verticalCenter
                    onPicked: (id) => face.slotPicked(id)
                    onLongPressed: (id) => face.slotLongPressed(id)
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
