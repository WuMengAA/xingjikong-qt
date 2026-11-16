import QtQuick 2.15
import "."

// 灵动岛 · 收起条上的单个组件槽（2026-11-04 · m16757/m16706 用户裁决）
//
// ── 为什么要有这个文件 ────────────────────────────────────────────
//   用户原话：「时钟什么的组件应该显示在**收起态**上，而不是放到页面里面」
//   「灵动岛触发展开除了通知，其他的改为按**收起态上面的各种按钮组件**进行展开，
//     长按进入编辑模式」。
//   实测本机 ClassIsland（`D:/Classlsland`）主界面：一条常驻横条上并排
//   「倒计时 | 天气 | 日期周次 | 时钟 | 课表简称条」——**组件就是横条上的单元**，
//   不是"展开后翻页看"的页面。本文件就是那个单元。
//
// ── 交互语义（与 ClassIsland 对齐）────────────────────────────────
//   · 单击 → picked(id)：宿主要「展开对应组件」并翻到那一面（不是随便展开概览）
//   · 长按 → longPressed(id)：宿主进编辑模式（可拖拽排序/增删）
//   · hover/press 用状态层（不改底色）——改底色是"塑料感"主因，同 §9.5
//
// ── 为什么不在这里读数据 ──────────────────────────────────────────
//   数据一律由宿主（IslandRoot）用 panelSource / bridge 取好传进来：
//   本文件只画 + 收点击。QML 不解析业务数据（§10.9）。
Item {
    id: slot
    // 兜底：任何一拍量不准都不许把字铺到邻槽上（宁可裁自己）。
    clip: true

    // ── 接口 ──────────────────────────────────────────────
    property var th: null
    property int faceId: -1          // 与 IslandLayoutModel 的 id 对齐
    property string icon: ""         // SvgIcon 名（空=不画图标）
    property string text: ""         // 主文案
    property string sub: ""          // 次要文案（如剩余分钟），可空
    property bool accent: false      // 正在发生（正在上课/倒计时到点）→ 强调色
    property bool wide: false        // 需要更宽（课表横条）
    property bool isClock: false     // 时钟槽：文案由 IslandClock 自己滴答（C++ 不逐秒 emit）
    property int scalePercent: 100   // 设置页 −/+ 缩放（80~140），与展开面同一个口径
    /** 宿主分给本槽的最大宽度（0 = 不限）。2026-11-07 用户报「灵动岛的宽度你还没做适配，
     *  不可能上课有人滑动组件来看没显示到的组件吧？」——收起条不再横滑，改为按槽数
     *  均分可用宽度，超出的文本 elide（教室大屏前没人会去拖横条）。 */
    property real maxWidth: 0
    // 课程进度条（2026-11-16 · m02514）：-1 = 无进度条；0~1 = 药丸贴底填充宽度。
    property real progress: -1
    signal picked(int id)
    signal longPressed(int id)

    // 缩放只动字号与药丸内边距/高度，不动布局位置 —— 否则整条会随缩放跳动。
    readonly property real k: scalePercent ? Math.max(0.6, Math.min(1.6, scalePercent / 100.0)) : 1.0
    // 被 maxWidth 夹住时主文案可分到的宽度（-1 = 不限，走隐式宽度）。
    // 宽度分账（2026-11-09 · 用户 m05666「组件字看不见，重叠了」）：
    // 旧版 _textCap 把 sub 按固定 30px 估，真实 sub（「第 10 周」「距离下课 12:34」）
    // 远超 30，而 sub Text 自己没有 width/elide ⇒ 窄槽下撑出边界、contentRow 居中
    // 溢出压到邻槽。现在主文案拿 60% 并 elide；副文案由 contentRow 夹宽 + clip
    // 兜底，不越界到邻槽（不给子项显式 width，见 contentRow 处注释）。
    readonly property real _fixedUsed: {
        let u = 20 * k
        if (icon !== "") u += 13 * k + 6
        if (sub !== "") u += 6
        return u
    }
    readonly property real _avail: maxWidth > 0 ? Math.max(0, maxWidth - slot._fixedUsed) : -1
    readonly property real _textCap: {
        if (slot._avail < 0) return -1
        return sub !== "" ? Math.max(24, Math.floor(slot._avail * 0.6))
                          : Math.max(24, slot._avail)
    }
    implicitWidth: {
        const raw = wide ? Math.min(360, contentRow.implicitWidth + 20 * k)
                         : contentRow.implicitWidth + 20 * k
        return (maxWidth > 0 && raw > maxWidth) ? maxWidth : raw
    }
    implicitHeight: 26 * k

    // 药丸底：收起条本身就是深色横条，槽底再深一档形成"按钮"层次。
    // 不用 border（§9.4 无边框原则），靠 surfaceVariant 色差 + 圆角。
    Rectangle {
        anchors.fill: parent
        radius: 8
        color: {
            if (th && th.surfaceVariant) return th.surfaceVariant
            return "#2A2A2A"
        }
        opacity: slot.accent ? 0.30 : 0.55
        // 按下时再压一点（状态层，不改色相）
        Rectangle {
            anchors.fill: parent
            radius: parent.radius
            color: th ? th.fg : "#FAFAFA"
            opacity: ma.pressed ? 0.10 : 0
            Behavior on opacity { NumberAnimation { duration: th ? th.durShort : 160 } }
        }
    }

    // 课程进度条：贴在药丸底边，不改槽高（不撑 26*k）。
    Rectangle {
        visible: slot.progress >= 0
        anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
        anchors.leftMargin: 8 * slot.k; anchors.rightMargin: 8 * slot.k; anchors.bottomMargin: 2 * slot.k
        height: 2 * slot.k
        radius: height / 2
        color: th ? Qt.alpha(th.sub, 0.35) : "#5A5A5A"
        Rectangle {
            objectName: "courseProgressFill"
            width: parent.width * Math.max(0, Math.min(1, slot.progress))
            height: parent.height
            radius: parent.radius
            color: th ? th.accent : "#D0BCFF"
        }
    }

    Row {
        id: contentRow
        anchors.centerIn: parent
        spacing: 6
        // 2026-11-09：夹住整行宽度并裁尾。给 subText 加显式 width（哪怕是条件
        // Binding）会让 Row 的 implicitWidth 多一条待 polish 的绑定链，maxWidth
        // 变 0 那一拍读不到新的自然宽（探针 A4 实测卡在 100、下一拍才 552）。
        // 改由 Row 自己夹宽 + clip 兜底，所有子项保持隐式宽，同拍即准。
        width: slot.maxWidth > 0 ? Math.min(implicitWidth, slot.maxWidth) : implicitWidth
        clip: true

        SvgIcon {
            visible: slot.icon !== ""
            anchors.verticalCenter: parent.verticalCenter
            name: slot.icon
            tint: slot.accent ? (th ? th.accent : "#D0BCFF") : (th ? th.sub : "#C8C8C8")
            px: 13 * slot.k
        }

        Text {
            id: mainText
            anchors.verticalCenter: parent.verticalCenter
            // 课表槽要横滚而不是省略 —— 见 wide 分支
            visible: !slot.isClock
            text: slot.text
            color: slot.accent ? (th ? th.accent : "#D0BCFF") : (th ? th.fg : "#FAFAFA")
            font.pixelSize: (th ? th.fsBody : 13) * slot.k
            font.weight: slot.accent ? Font.Medium : Font.Normal
            // 2026-11-07：被 maxWidth 夹窄时不再依赖横条滚动，直接 elide 保读得清
            width: slot._textCap > 0 ? Math.min(implicitWidth, slot._textCap) : implicitWidth
            elide: Text.ElideRight
            maximumLineCount: 1
        }

        // 时钟槽：走共用的 IslandClock（500ms 滴答），与旧收起条同一份实现，
        // 不新造第二套秒针（两套秒针必然在一秒里对不上）。
        IslandClock {
            visible: slot.isClock
            anchors.verticalCenter: parent.verticalCenter
            theme: slot.th
            timePx: (slot.th ? slot.th.fsBody : 13) * slot.k
        }

        Text {
            id: subText
            visible: slot.sub !== ""
            anchors.verticalCenter: parent.verticalCenter
            text: slot.sub
            color: th ? th.sub : "#C8C8C8"
            font.pixelSize: (th ? th.fsNote : 12) * slot.k
            elide: Text.ElideRight
            maximumLineCount: 1
        }
    }

    // 点击 + 长按：两个独立 handler，TapHandler 的 longPressed 与 tapped 互斥
    // （长按超过 longPressThreshold 后松手不再触发 tapped）。
    // ⚠️ 不能用 MouseArea + Timer 自造：Qt 的 TapHandler 已处理"移动即取消"，
    //    自造版在横滑（DragHandler 抢事件）时会把滑动误判成长按。
    TapHandler {
        acceptedButtons: Qt.LeftButton
        longPressThreshold: 0.8
        onTapped: slot.picked(slot.faceId)
        onLongPressed: slot.longPressed(slot.faceId)
    }

    // ma 只为状态层的 pressed 读数（TapHandler 没有 pressed 属性）。
    // 不参与手势判定 —— passive 不抢 grab。
    MouseArea {
        id: ma
        anchors.fill: parent
        acceptedButtons: Qt.NoButton   // 只报 hover/pressed，不吃点击
        hoverEnabled: true
    }
}
