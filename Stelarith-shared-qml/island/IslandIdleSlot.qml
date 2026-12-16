import QtQuick 2.15
import "."

// 灵动岛 · 收起条单个组件槽。数据全由宿主算好传进来，本件只画 + 收点击（§10.9）。
// 课表槽（id 7）两种画法：blocks 非空 → ClassTopLand 式今天全部课方块序列；否则纯文字。
// 单击 → picked(id) 指路到对应界面；长按 → longPressed(id) 进编辑。
Item {
    id: slot
    clip: true
    // 组件级透明度（30..100 → 0.3..1.0）。visible 仍是独立开关，不混为一谈。
    opacity: slot._pOpacity

    // ── 接口 ──────────────────────────────────────────────
    property var th: null
    property int faceId: -1
    property string icon: ""
    property string text: ""
    property string sub: ""
    property bool accent: false
    property bool wide: false
    property bool isClock: false
    property int scalePercent: 100
    property real maxWidth: 0
    property real progress: -1
    property var blocks: []       // 任务123：今天全部课 [{ch,state,progress}]
    property string remain: ""    // 任务123：当前节倒计时 mm:ss
    // 2026-12-13 组件属性层（对标 ClassIsland ComponentSettings）：C++ 侧
    // IslandBarModel 下发 {opacity,fixedW,fontTier,fg,bg,radius,margin*}。
    // 未配置 ⇒ 空对象 ⇒ 全走主题令牌，老机器零回归。fixedW 已在 C++ 侧进 needPx，
    // QML 侧吃 maxWidth 即可；这里消费剩下五项。
    property var slotProps: ({})
    signal picked(int id)
    signal longPressed(int id)

    readonly property real k: scalePercent ? Math.max(0.6, Math.min(1.6, scalePercent / 100.0)) : 1.0
    readonly property real _pOpacity: slotProps.opacity !== undefined
        ? Math.max(0.3, Math.min(1.0, slotProps.opacity / 100.0)) : 1.0
    readonly property real _pRadius: slotProps.radius > 0 ? slotProps.radius : 8
    readonly property real _pFont: {
        // 2026-12-16：字体像素（组件显示设置 → 字体大小）优先；未设按档位/主题。
        if (slotProps.fontPx > 0) return Math.max(6, Math.min(200, slotProps.fontPx)) * slot.k
        const t = slotProps.fontTier || "body"
        const base = t === "secondary" ? 11 : t === "emphasized" ? 15 : t === "large" ? 17
                   : (th ? th.fsBody : 13)
        return base * slot.k
    }
    readonly property color _pFg: (slotProps.fg && slotProps.fg !== "")
        ? slotProps.fg
        : (slot.accent ? (th ? th.accent : "#D0BCFF") : (th ? th.fg : "#FAFAFA"))
    readonly property bool _pHidden: slotProps.visible === false
    readonly property string _pPlaceholder: slotProps.placeholder ? String(slotProps.placeholder) : "已隐藏"
    readonly property real _fixedUsed: {
        let u = 20 * k
        if (icon !== "") u += 13 * k + 6
        if (sub !== "") u += 6
        return u
    }
    readonly property real _avail: maxWidth > 0 ? Math.max(0, maxWidth - slot._fixedUsed) : -1
    readonly property real _textCap: {
        if (slot._avail < 0) return -1
        // 2026-12-13：有 sub 时主文字占比 0.6 → 0.72。「周日 12/13」在 0.6 档只剩「周日 1…」。
        return sub !== "" ? Math.max(24, Math.floor(slot._avail * 0.8)) : Math.max(24, slot._avail)
    }
    implicitWidth: {
        if (slot._pHidden) return placeholderText.implicitWidth + 16 * slot.k
        // 课表方块模式：宽度必须由方块序列决定（旧版恒走 contentRow 会塌成 20px，见 12-13 根因记录）。
        if (slot.blocks.length > 0) {
            if (slot.maxWidth > 0) return slot.maxWidth
            const n = slot.blocks.length
            const blocksW = n * 24 * slot.k + (n - 1) * 3 + 16 * slot.k
            const extra = (slot.remain !== "" || slot.sub !== "") ? 40 * slot.k : 0
            return blocksW + extra
        }
        const raw = wide ? Math.min(360, contentRow.implicitWidth + 20 * k)
                         : contentRow.implicitWidth + 20 * k
        return (maxWidth > 0 && raw > maxWidth) ? maxWidth : raw
    }
    implicitHeight: 26 * k

    // 药丸底：靠 surfaceVariant 色差 + 圆角，不用 border（§9.4）
    Rectangle {
        anchors.fill: parent; radius: slot._pRadius
        color: th && th.surfaceVariant ? th.surfaceVariant : "#2A2A2A"
        opacity: slot.accent ? 0.30 : 0.55
        Rectangle {
            anchors.fill: parent; radius: parent.radius
            color: th ? th.fg : "#FAFAFA"
            opacity: ma.pressed ? 0.10 : 0
            Behavior on opacity { NumberAnimation { duration: th ? th.durShort : 160 } }
        }
    }

    Text { id: placeholderText; visible: slot._pHidden; anchors.centerIn: parent; text: slot._pPlaceholder; color: th ? th.sub : "#C8C8C8"; font.pixelSize: (th ? th.fsNote : 12) * slot.k; maximumLineCount: 1 }
    // 课程进度条（纯文字模式）：贴底，不撑高
    Rectangle {
        visible: !slot._pHidden && slot.progress >= 0 && slot.blocks.length === 0
        anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
        anchors.leftMargin: 8 * slot.k; anchors.rightMargin: 8 * slot.k; anchors.bottomMargin: 2 * slot.k
        height: 2 * slot.k; radius: height / 2
        color: th ? Qt.alpha(th.sub, 0.35) : "#5A5A5A"
        Rectangle {
            objectName: "courseProgressFill"
            width: parent.width * Math.max(0, Math.min(1, slot.progress))
            height: parent.height; radius: parent.radius
            color: th ? th.accent : "#D0BCFF"
        }
    }

    // ── 纯文字模式（时钟/日期/倒计时，或无 blocks 的课表）────────
    Row {
        id: contentRow
        visible: !slot._pHidden && slot.blocks.length === 0
        anchors.centerIn: parent
        spacing: 6
        clip: true
        width: slot.maxWidth > 0 ? Math.min(implicitWidth, slot.maxWidth) : implicitWidth
        SvgIcon {
            visible: slot.icon !== ""
            anchors.verticalCenter: parent.verticalCenter
            name: slot.icon
            tint: slot.accent ? (th ? th.accent : "#D0BCFF") : (th ? th.sub : "#C8C8C8")
            px: 13 * slot.k
        }
        Text {
            visible: !slot.isClock
            anchors.verticalCenter: parent.verticalCenter
            text: slot.text
            color: slot._pFg
            font.pixelSize: slot._pFont
            font.weight: slot.accent ? Font.Medium : Font.Normal
            width: slot._textCap > 0 ? Math.min(implicitWidth, slot._textCap) : implicitWidth
            elide: Text.ElideRight; maximumLineCount: 1
        }
        IslandClock {
            visible: slot.isClock
            anchors.verticalCenter: parent.verticalCenter
            theme: slot.th
            timePx: slot._pFont
        }
        Text {
            visible: slot.sub !== ""
            anchors.verticalCenter: parent.verticalCenter
            text: slot.sub
            color: th ? th.sub : "#C8C8C8"
            font.pixelSize: (th ? th.fsNote : 12) * slot.k
            elide: Text.ElideRight; maximumLineCount: 1
        }
    }

    // ── 任务123「课表完整版」：每节一个方块；状态/首字/进度全由 C++ 算好，宽按槽可用宽均分（下限 11px）。
    readonly property real _blockW: {
        const n = slot.blocks.length
        if (n <= 0) return 24 * slot.k
        if (slot.maxWidth <= 0) return 24 * slot.k
        const fixed = 16 * slot.k + ((slot.remain !== "" || slot.sub !== "") ? 40 * slot.k : 0)
        const room = slot.maxWidth - fixed - (n - 1) * 3
        // 下限 11：方块模式目前不在用（课表走文字连排），但别再把格子压到 6px ——
        // 6px 时字只剩 3~4px，实机「啥也看不见」。
        return Math.max(11 * slot.k, Math.min(24 * slot.k, room / n))
    }
    Row {
        visible: !slot._pHidden && slot.blocks.length > 0
        anchors.left: parent.left; anchors.leftMargin: 8 * slot.k
        anchors.verticalCenter: parent.verticalCenter
        spacing: 3
        Repeater {
            model: slot.blocks
            delegate: Rectangle {
                required property var modelData
                readonly property bool now: modelData.state === "now"
                width: slot._blockW; height: 20 * slot.k; radius: 4
                color: !now && modelData.state === "empty" ? "transparent"
                     : now ? (slot.th ? slot.th.accent : "#4A90D9")
                     : (modelData.state === "past" ? (slot.th ? Qt.alpha(slot.th.sub, 0.25) : "#3A3A3A")
                     : (slot.th ? Qt.alpha(slot.th.sub, 0.5) : "#5A5A5A"))
                Text {
                    // 2026-12-15：停用的节留一个「·」占位，让第 N 个方块永远等于第 N 节。
                    anchors.centerIn: parent; text: modelData.ch
                    opacity: modelData.state === "empty" ? 0.35 : 1
                    z: 2                       // 压在当前节贴底进度条之上，首字不被白条盖住
                    color: now ? "#FFFFFF" : (slot.th ? slot.th.fg : "#FAFAFA")
                    font.pixelSize: Math.min(11 * slot.k, slot._blockW * 0.62)
                    font.weight: now ? Font.Medium : Font.Normal
                }
                Rectangle {
                    visible: now
                    anchors.left: parent.left; anchors.bottom: parent.bottom
                    width: parent.width * Math.max(0, Math.min(1, modelData.progress || 0))
                    height: 2; color: "#FFFFFF"
                }
            }
        }
    }
    Text {
        visible: !slot._pHidden && slot.blocks.length > 0 && (slot.remain !== "" || slot.sub !== "")
        anchors.right: parent.right; anchors.rightMargin: 8 * slot.k
        anchors.verticalCenter: parent.verticalCenter
        text: slot.remain !== "" ? slot.remain : slot.sub
        color: slot.accent ? (th ? th.accent : "#D0BCFF") : (th ? th.sub : "#C8C8C8")
        font.pixelSize: (th ? th.fsNote : 12) * slot.k
        font.weight: Font.Medium
    }

    TapHandler {
        acceptedButtons: Qt.LeftButton
        longPressThreshold: 0.8
        onTapped: slot.picked(slot.faceId)
        onLongPressed: slot.longPressed(slot.faceId)
    }
    MouseArea {
        id: ma
        anchors.fill: parent
        acceptedButtons: Qt.NoButton
        hoverEnabled: true
    }
}
