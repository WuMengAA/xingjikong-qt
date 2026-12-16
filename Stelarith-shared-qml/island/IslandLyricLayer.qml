pragma ComponentBehavior: Bound
import QtQuick 2.15

// 灵动岛 · 歌词层（2026-11-08 P3）
//
// 纯排版：数据全部来自 C++ 强类型 Model（stelarith::voicehub::LyricTrackModel），
// 本件零网络、零 JSON、零计算（AGENTS.md §10.9 QML 纯净封杀令）。
// 独立成件的原因：IslandMediaFace.qml 已有 101 行，再塞歌词会撞 200 行红线（§10.5）。
// ⚠️ id 不能叫 layer —— Item 有内建 layer 属性，会遮蔽并把 th.* 解析成 QQuickItemLayer。
//
// 接口：
//   th            主题令牌（必传）
//   lyricCtl      VoiceHubLyrics 对象（可为 null ⇒ 整层隐藏）
//   headerTitle   歌名（歌词接管标题区后仍保留这一行小字）
//   headerArtist  歌手
Item {
    id: lyr
    property var th: null
    property var lyricCtl: null
    property int maxRows: 2
    property string headerTitle: ""
    property string headerArtist: ""

    visible: !!(lyricCtl && lyricCtl.model && lyricCtl.model.count > 0)
    clip: true

    Text {
        id: head
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        text: lyr.headerTitle + (lyr.headerArtist !== "" ? "  /  " + lyr.headerArtist : "")
        color: lyr.th ? lyr.th.sub : "#6E6E6E"
        font.pixelSize: 10
        elide: Text.ElideRight
    }

    // 当前行的逐字进度：由 lyricCtl.wordProgress 每秒更新（C++ 侧本地外推）。
    ListView {
        id: lv
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: head.bottom
        anchors.topMargin: 2
        anchors.bottom: parent.bottom
        interactive: false
        model: lyr.lyricCtl ? lyr.lyricCtl.model : null

        delegate: Item {
            id: row
            required property var model
            width: lv.width
            height: 28
            readonly property bool active: !!model.isActive
            readonly property double prog: model.wordProgress || 0
            readonly property string lyricText: model.text || ""
            readonly property string transText: model.translation || ""

            Text {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                text: row.transText !== "" ? row.lyricText + "  /  " + row.transText : row.lyricText
                color: row.active
                       ? (lyr.th ? lyr.th.accent : "#6750A4")
                       : (lyr.th ? lyr.th.sub : "#6E6E6E")
                font.pixelSize: row.active ? 15 : 12
                font.weight: row.active ? Font.Bold : Font.Normal
                elide: Text.ElideRight
                maximumLineCount: 1
            }
            // 逐字高亮：叠一层同文本、按 prog 裁剪宽度（不用 ShaderEffect，低配教室机也能跑）
            Item {
                visible: row.active && row.prog > 0
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                width: Math.max(0, Math.min(1, row.prog)) * parent.width
                height: 20
                clip: true
                Text {
                    width: lv.width
                    text: row.lyricText
                    color: lyr.th ? lyr.th.fg : "#161616"
                    font.pixelSize: 15
                    font.weight: Font.Bold
                    elide: Text.ElideRight
                    maximumLineCount: 1
                }
            }
        }
    }

    // 保持在当前行附近；Model 的 activeIndex 变化时自动滚过去。
    Connections {
        target: lyr.lyricCtl
        ignoreUnknownSignals: true
        function onFrameChanged() {
            if (!lv.model || lyr.lyricCtl.activeIndex < 0) return
            lv.positionViewAtIndex(lyr.lyricCtl.activeIndex, ListView.Center)
        }
    }
}
