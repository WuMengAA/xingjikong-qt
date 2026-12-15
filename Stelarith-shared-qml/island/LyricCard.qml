pragma ComponentBehavior: Bound
import QtQuick 2.15
import "."

// 灵动岛 · 歌词浮层（2026-11-24）
//
// 风格约束：**跟岛是同一套语言**，不是另起一张海报。
//   · 底色/字号/间距/圆角/动效全部走 IslandTheme 令牌（th.bg / th.fg / th.sub / th.accent /
//     rCard / fsTitle / fsNote / durLong / easeStandard）；
//   · 圆角 rCard=10、1px 发丝描边、只用淡紫 accent 点一处（进度与播放态小点）；
//   · 不引入黑胶、环境光、ON AIR、大字号这些岛里没有的东西；
//   · 层级照抄岛：状态行 → 曲名行 → 内容区 → 底部进度。
//
// 数据纯输入：title/artist/lines([{t,text}])/positionMs/durationMs/paused。
// 卡片只按墙钟外推显示位置（暂停冻结），真值由桥下一次推送修正。
Item {
    id: card

    IslandTheme { id: th; light: false }

    property var info: ({})
    property bool closing: false

    readonly property var lines: info.lines || []
    readonly property double basePos: Number(info.positionMs || 0)
    readonly property double totalMs: Number(info.durationMs || 0)
    readonly property bool paused: !!info.paused
    property double openAt: Date.now()
    onInfoChanged: {
        card.openAt = Date.now()
        card.nowPos = card.basePos
    }

    property double nowPos: basePos
    Timer {
        interval: 50
        repeat: true
        running: !card.paused
        onTriggered: card.nowPos = card.basePos + (Date.now() - card.openAt)
    }

    readonly property int activeIndex: {
        const ls = card.lines
        let idx = -1
        for (let i = 0; i < ls.length; ++i) {
            if (Number(ls[i].t || 0) <= card.nowPos) idx = i
            else break
        }
        return idx
    }
    readonly property double lineProgress: {
        const ls = card.lines
        const i = card.activeIndex
        if (i < 0 || i + 1 >= ls.length) return 0
        const a = Number(ls[i].t || 0)
        const b = Number(ls[i + 1].t || 0)
        if (b <= a) return 0
        return Math.max(0, Math.min(1, (card.nowPos - a) / (b - a)))
    }

    function mmss(ms) {
        ms = Math.max(0, ms)
        const s = Math.floor(ms / 1000)
        const m = Math.floor(s / 60)
        const r = s % 60
        return (m < 10 ? "0" : "") + m + ":" + (r < 10 ? "0" : "") + r
    }
    function escHtml(s) {
        return String(s).replace(/&/g, "&amp;").replace(/</g, "&lt;")
                        .replace(/>/g, "&gt;").replace(/"/g, "&quot;")
    }
    // 当前行：已唱 fg、未唱 sub 压暗。字符级粒度，依赖 lineProgress 自动重算。
    function activeHtml() {
        const i = card.activeIndex
        if (i < 0 || i >= card.lines.length) return ""
        const txt = card.lines[i].text || ""
        if (txt.length === 0) return ""
        const n = Math.max(0, Math.min(txt.length, Math.floor(card.lineProgress * txt.length + 0.0001)))
        return '<font color="#FAFAFA">' + card.escHtml(txt.slice(0, n)) + "</font>"
             + '<font color="#6E6E6E">' + card.escHtml(txt.slice(n)) + "</font>"
    }

    // 进场沿用岛的统一动效令牌：380ms / easeStandard，位移只有 8px。
    property bool entered: false
    scale: card.closing ? 0.985 : (card.entered ? 1.0 : 0.985)
    opacity: card.closing ? 0.0 : (card.entered ? 1.0 : 0.0)
    y: card.closing ? 6 : (card.entered ? 0 : 8)
    Behavior on scale {
        NumberAnimation { duration: th.durLong; easing.type: Easing.Bezier; easing.bezierCurve: th.easeStandard }
    }
    Behavior on opacity {
        NumberAnimation { duration: th.durMid; easing.type: Easing.Bezier; easing.bezierCurve: th.easeStandard }
    }
    Behavior on y {
        NumberAnimation { duration: th.durLong; easing.type: Easing.Bezier; easing.bezierCurve: th.easeStandard }
    }
    Component.onCompleted: Qt.callLater(function() { card.entered = true })

    // ══════════════════════════════════════════════════════════
    // 卡片（岛同款深灰玻璃）
    // ══════════════════════════════════════════════════════════
    Rectangle {
        anchors.fill: parent
        radius: th.rCard
        color: th.bg
        border.width: 1
        border.color: "#33FFFFFF"

        // 顶部一道极淡高光，和岛活动态的描边同观感
        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.leftMargin: th.spM
            anchors.rightMargin: th.spM
            anchors.topMargin: 1
            height: 1
            color: "#12FFFFFF"
        }

        // ── 头部：播放态 + 时间 ──────────────────────────────
        Item {
            id: head
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.leftMargin: th.spXL
            anchors.rightMargin: th.spXL
            anchors.topMargin: th.spL
            height: 18

            Row {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                spacing: th.spS

                Rectangle {
                    width: 5; height: 5; radius: 2.5
                    anchors.verticalCenter: parent.verticalCenter
                    color: card.paused ? th.sub : th.accent
                    opacity: card.paused ? 0.5 : 1.0
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: card.paused ? "已暂停" : "正在播放"
                    color: card.paused ? th.sub : th.accent
                    font.pixelSize: th.fsNote
                }
            }

            Text {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                text: card.mmss(card.nowPos) + " / " + card.mmss(card.totalMs)
                color: th.sub
                font.pixelSize: th.fsNote
                font.family: "Consolas"
                opacity: 0.75
            }
        }

        // ── 曲名（只用岛标题那一档 15px bold）────────────────
        Text {
            id: songTitle
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: head.bottom
            anchors.leftMargin: th.spXL
            anchors.rightMargin: th.spXL
            anchors.topMargin: 3
            text: (card.info.title || "未命名曲目")
                  + (card.info.artist ? "  ·  " + card.info.artist : "")
            color: th.fg
            font.pixelSize: th.fsTitle
            font.weight: Font.Bold
            elide: Text.ElideRight
        }

        // ── 歌词：焦点只有当前一句，上下句做景深 ────────────────
        Item {
            id: viewport
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: songTitle.bottom
            anchors.bottom: foot.top
            anchors.leftMargin: th.spL
            anchors.rightMargin: th.spL
            anchors.topMargin: th.spS
            anchors.bottomMargin: th.spXS
            clip: true

            ListView {
                id: lv
                anchors.fill: parent
                interactive: false
                model: card.lines
                spacing: 0

                delegate: Item {
                    id: row
                    required property int index
                    required property var modelData
                    width: lv.width
                    readonly property bool active: index === card.activeIndex
                    readonly property int dist: Math.abs(index - card.activeIndex)
                    height: active ? 42 : 20
                    Behavior on height {
                        NumberAnimation { duration: th.durMid; easing.type: Easing.Bezier; easing.bezierCurve: th.easeStandard }
                    }

                    Text {
                        visible: !row.active
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        text: row.modelData.text || ""
                        horizontalAlignment: Text.AlignHCenter
                        color: th.sub
                        opacity: row.dist === 1 ? 0.55 : (row.dist === 2 ? 0.28 : 0.12)
                        font.pixelSize: th.fsNote
                        elide: Text.ElideRight
                        maximumLineCount: 1
                        Behavior on opacity { NumberAnimation { duration: th.durShort } }
                    }

                    Text {
                        visible: row.active
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        text: card.activeHtml()
                        textFormat: Text.RichText
                        horizontalAlignment: Text.AlignHCenter
                        font.pixelSize: 22
                        font.weight: Font.Bold
                        maximumLineCount: 1
                        clip: true
                    }
                }

                Behavior on contentY {
                    NumberAnimation { duration: th.durLong; easing.type: Easing.Bezier; easing.bezierCurve: th.easeStandard }
                }
                Component.onCompleted: Qt.callLater(function() {
                    if (card.activeIndex >= 0) lv.positionViewAtIndex(card.activeIndex, ListView.Center)
                })
            }

            // 上下渐隐：贴岛内容区的"进出"观感，不做硬裁切
            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                height: th.spM
                gradient: Gradient {
                    GradientStop { position: 0.0; color: "#E61E1E1E" }
                    GradientStop { position: 1.0; color: "#001E1E1E" }
                }
            }
            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                height: th.spM
                gradient: Gradient {
                    GradientStop { position: 0.0; color: "#001E1E1E" }
                    GradientStop { position: 1.0; color: "#E61E1E1E" }
                }
            }

            Connections {
                target: card
                function onActiveIndexChanged() {
                    if (card.activeIndex >= 0)
                        Qt.callLater(function() { lv.positionViewAtIndex(card.activeIndex, ListView.Center) })
                }
            }
        }

        // ── 底部：岛同款 1px 进度，强调色只出现这一处 ─────────────
        Item {
            id: foot
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.leftMargin: th.spXL
            anchors.rightMargin: th.spXL
            anchors.bottomMargin: th.spL
            height: 2

            Rectangle {
                anchors.fill: parent
                color: "#22FFFFFF"
            }
            Rectangle {
                anchors.left: parent.left
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                width: card.totalMs > 0
                    ? Math.max(0, parent.width * Math.min(1, card.nowPos / card.totalMs))
                    : 0
                color: th.accent
                Behavior on width {
                    NumberAnimation { duration: th.durXShort; easing.type: Easing.OutCubic }
                }
            }
        }
    }
}
