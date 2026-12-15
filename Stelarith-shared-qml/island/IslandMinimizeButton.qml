import QtQuick 2.15
import "."

// 「收起最小化」按钮（2026-11-04 · m18334 用户点单）
//
// 放在完整收起条右端（铃铛左边）。点了 → islandCapsule.minimize()，把整条
// 缩成 112×26 的小胶囊，撑到本时段结束再弹回来。
//
// ── 为什么单独一个文件 ─────────────────────────────────────────────
//   IslandIdleFace.qml 已 194 行、红线 200；按钮自带状态层 + hover + 命中
//   三件套，塞进去必然破线（且那三件套别处还用得上）。
//
// ── 为什么用 TapHandler 而不是 MouseArea 点 ───────────────────────
//   外面的整条 MouseArea（idleBarMA）也要接点击；两个 MouseArea 会互相吞。
//   TapHandler 是「子件先抢」语义，抢到了外层就不会再收到，正是这里要的。
//
// ── 图标为什么是 chevron-right ────────────────────────────────────
//   resources/icons 里**没有** minimize / minus（44 个 svg 全量核对过），
//   拿一个不存在的名字去 image://svgicon/ 只会得到空图（静默失败）。
//   chevron-right 的"指向内侧"语义在一条贴顶横条上读起来就是"收回"。
Item {
    id: btn

    property var th: null
    property bool hovered: false
    property string iconName: "chevron-right"
    /** 2026-11-11：图标旋转角（度）。用户点单「这个箭头要朝上，而不是朝右」
     *  ⇒ -90 即把 chevron-right 转成朝上。图标库无 arrow-up，旋转现成矢量
     *  是既有合规做法（不引第三方图标、不新增资源）。 */
    property int iconRotation: 0

    // 2026-12-13 根因：Item 的 width 默认是 0，`implicitWidth` 只是建议值 ——
    // 放进 Row 时被 Row 采纳，改成绝对定位（anchors.right）后没人再设 width，
    // 三个按钮全塌成 0 宽 ⇒ 实机「岛右侧的铃铛/工具/设置」从来没渲染出来。
    property real size: 18
    width: size
    height: size
    signal clicked()

    Rectangle {
        anchors.centerIn: parent
        width: btn.size
        height: btn.size
        radius: btn.size / 2
        color: btn.th ? btn.th.fg : "#FAFAFA"
        opacity: btn.hovered ? 0.34 : 0.22
        Behavior on opacity { NumberAnimation { duration: btn.th ? btn.th.durShort : 160 } }
    }

    SvgIcon {
        anchors.centerIn: parent
        name: btn.iconName
        tint: btn.th ? Qt.alpha(btn.th.fg, 0.82) : "#C8C8C8"
        px: Math.round(btn.size * 0.78)
        rotation: btn.iconRotation
        Behavior on rotation { NumberAnimation { duration: btn.th ? btn.th.durShort : 160 } }
    }

    TapHandler {
        acceptedButtons: Qt.LeftButton
        onTapped: btn.clicked()
    }

    // hover 只做视觉反馈，不吃点击（acceptedButtons: NoButton）
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.NoButton
        hoverEnabled: true
        onEntered: btn.hovered = true
        onExited: btn.hovered = false
    }
}


