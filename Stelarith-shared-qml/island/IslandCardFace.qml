import QtQuick 2.15
import "."

// 状态栏 · 居中卡片面（Centered，2026-10-17）
//
// ── 为什么需要它（这不是"再加一种样式"，是在补一个**缺失**）──────
//   `IslandOverlay::paintEvent()` 在 QML 就绪时第一句就 `return` —— 也就是
//   **所有形态都由 QML 画**。但 IslandRoot 里此前只有 capsule / banner / mini
//   三套版式，`form === "centered"` 落进了胶囊的 else 分支：
//     窗口最宽 560、高 240/280 却套 `radius = height/2 = 100` 的圆角 + 胶囊排版
//     ⇒ 观感是"一张被拉圆的黑卡，按钮从左边被裁掉"。
//   用户说的"很多通知样式不符合审美"，根因就是这个（不是配色主观问题）。
//
// ── 与 C++ 手绘版的关系 ──────────────────────────────────────
//   `paintBigForm()` 现在**只作兜底**（QML 加载失败时才有画面）。
//   本面按 QML/主题体系重排，不逐像素复刻手绘版：
//     · 字号走 th.fs* 令牌（体系 12/13/14/15/18/24/36…），手绘版用的是裸 QFont；
//     · 圆角由 IslandSurface 画 G2（曲率连续），手绘版是 addRoundedRect 的圆弧；
//     · 内容整体垂直居中（Column.centerIn），手绘版是贴顶累加 cursorY ——
//       按钮行一出现就更容易溢出（520×250 里尤其明显）。
Item {
    id: cardFace
    objectName: "islandCardFace"   // 2026-11-28 验收：测试口读内容透明度

    // ── 接口（由 IslandRoot 显式传入；隐式作用域不会跟着搬进独立文件）──
    property var    th: null
    property string icon: ""
    property string title: ""
    property string desc: ""
    property string severity: ""
    property var    actions: []
    property var    bridgeRef: null
    // 2026-10-17「通知写上时间」：发生时刻（HH:mm）。放**卡片右上角**，
    // 不塞进居中的 Column —— 塞进去会让整块内容往下坠，且图标+标题本来就居中。
    property string time: ""
    // 2026-11-28：壳高由 IslandRoot 传入。卡片内容等壳长到 120px 才淡入，
    // 避免从 40×40 圆直接切卡片时「字先出来、壳还在长」。
    property real shellHeight: 240
    property bool _revealed: false

    IslandRevealTimeline {
        id: intro
        duration: cardFace.th ? cardFace.th.durLong : 380
        distance: 10
    }

    property string _motionKey: ""

    function _playMotion() {
        if (!cardFace.visible) return
        var k = cardFace.icon + "|" + cardFace.title + "|" + cardFace.desc + "|" + cardFace.time
        if (k === cardFace._motionKey) return
        cardFace._motionKey = k
        bellIcon.play(cardFace.icon)
    }
    function playIntro() {
        intro.play()
        cardFace._playMotion()
    }
    function resetIntro() {
        intro.reset()
        cardFace._motionKey = ""
        bellIcon.stop()
    }
    onVisibleChanged: if (!visible) { cardFace._motionKey = ""; bellIcon.stop() }

    readonly property color tintColor: {
        if (cardFace.severity === "urgent") return cardFace.th ? cardFace.th.severityUrgent : "#B3261E"
        if (cardFace.severity === "inform") return cardFace.th ? cardFace.th.severityInform : "#C88C0A"
        if (cardFace.severity === "remind") return cardFace.th ? cardFace.th.severityRemind : "#148C3C"
        return cardFace.th ? cardFace.th.accent : "#D0BCFF"
    }

    // 遮罩铃铛飞到正片铃铛的位置：CardFace 与 root 同尺寸同原点，col 坐标可直接给 root。
    readonly property real bellCenterX: width / 2
    readonly property real bellCenterY: (col.height > 20) ? col.y + bellIcon.y + bellIcon.height / 2
                                                                 : height / 2 - 52

    Column {
        id: col
        anchors.centerIn: parent
        // 内容宽：卡片 520 时是 420，两侧各留 50；窄屏（<300）时退到 width-48
        width: Math.min(parent.width - 48, 420)
        spacing: 0
        opacity: cardFace._revealed ? 1 : 0

        MotionIconSlot {
            id: bellIcon
            objectName: "cardFaceBell"   // 2026-11-28 验收：测试口读铃铛旋转角
            name: cardFace.icon
            tint: cardFace.tintColor
            px: 34
            visible: cardFace.icon !== ""
            anchors.horizontalCenter: parent.horizontalCenter
            rotation: 0
            transformOrigin: Item.Center
            opacity: intro.iconP
            scale: 0.76 + 0.24 * intro.iconP
        }
        Item {
            width: 1
            height: cardFace.icon !== "" ? 16 : 0
        }

        Text {
            objectName: "cardFaceTitle"   // 2026-11-28 验收：测试口核对居中卡片标题
            width: parent.width
            visible: cardFace.title !== ""
            text: cardFace.title
            color: cardFace.th ? cardFace.th.fg : "#FAFAFA"
            font.pixelSize: cardFace.th ? cardFace.th.fsTitleMd : 24
            font.weight: Font.DemiBold
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            maximumLineCount: 2
            elide: Text.ElideRight
            lineHeight: 0.95
            opacity: intro.titleP
            transform: Translate { y: intro.offset(intro.titleP) }
        }

        Item {
            width: 1
            height: (cardFace.title !== "" && cardFace.desc !== "") ? 10 : 0
        }

        Text {
            objectName: "cardFaceDesc"   // 2026-11-28 验收：测试口核对居中卡片描述
            width: parent.width
            visible: cardFace.desc !== ""
            text: cardFace.desc
            color: cardFace.th ? cardFace.th.sub : "#C8C8C8"
            font.pixelSize: cardFace.th ? cardFace.th.fsBadge : 14
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            maximumLineCount: 3
            elide: Text.ElideRight
            opacity: intro.descP
            transform: Translate { y: intro.offset(intro.descP) }
        }

        Item {
            width: 1
            height: cardFace.actions.length > 0 ? 20 : 0
        }

        Row {
            id: btnRow
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 8
            visible: cardFace.actions.length > 0
            opacity: intro.extraP
            transform: Translate { y: intro.offset(intro.extraP) }

            Repeater {
                model: cardFace.actions
                delegate: ActionButton {
                    theme: cardFace.th
                    label: modelData && modelData.label ? modelData.label : String(modelData)
                    role: modelData && modelData.role ? modelData.role
                                                      : (index === 0 ? "primary" : "secondary")
                    onClicked: {
                        if (cardFace.bridgeRef && cardFace.bridgeRef.fireAction)
                            cardFace.bridgeRef.fireAction(label)
                    }
                }
            }
        }
    }

    // 发生时刻（右上角）：12px 次色。只在有内容时出现（媒体态由 root 侧给空串）。
    Text {
        id: cTime
        visible: cardFace.time !== ""
        anchors.right: parent.right
        anchors.rightMargin: 24
        anchors.top: parent.top
        anchors.topMargin: 18
        text: cardFace.time
        color: cardFace.th ? cardFace.th.sub : "#C8C8C8"
        font.pixelSize: cardFace.th ? cardFace.th.fsNote : 12
        opacity: cardFace._revealed ? intro.extraP : 0
        transform: Translate { y: intro.offset(intro.extraP) }
    }
}
