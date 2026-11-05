import QtQuick 2.15

// 滚动文本条（替代 src/island.cpp 的 m_marqueeX 手绘滚动）
//
// 行为（2026-11-05 收口）：
//   · 文本宽 > 可视宽才滚；不超宽时静止左对齐（不滚）—— 即用户要求「超出岛面长度就滚动」
//   · 连续循环：同一文本并排两份、中间留 gap，滚过一个周期（文本宽+gap）立刻回位，
//     **任何时刻可视区都有字**。旧实现是"滚出去再从右侧整条进场"，中间有
//     (文本宽+可视宽)/speed 秒的空白 —— 长文本在 680 岛面上能空出 8 秒，观感就是空条。
//   · 首帧可见：xOff 起点 0（左缘对齐）。旧实现起点是 width（完全在右边界外），
//     要么等很久才滚进来，要么看起来就是没内容。
//   · 速度 32px/s 起，可调；paused 停住。
//
// 用法：MarqueeText { width: 200; text: "..."; theme: root.th }
Item {
    id: marquee
    clip: true

    property string text: ""
    property var theme
    property bool paused: false
    property int speed: 32          // px/s
    property int px: 13             // 字号
    property bool bold: false
    property int gap: 48            // 循环时两份文本之间的空隙

    readonly property bool running: text !== "" && !paused
                                    && label.implicitWidth > marquee.width
    property real xOff: 0

    // ⚠️ 用真实 elapsed 算位移，不用固定 16ms/帧。
    //    Timer 抖了（掉帧/系统忙）时固定步长会漂移，用 Date.now() 保证速度恒定。
    property real _lastTs: 0

    implicitHeight: label.implicitHeight

    // 滚动条带：两份文本并排，循环平移 —— 保证任何时刻都有内容覆盖可视区。
    Item {
        id: strip
        x: marquee.running ? marquee.xOff : 0
        width: label.implicitWidth * 2 + marquee.gap
        height: marquee.height

        Text {
            id: label
            x: 0
            text: marquee.text
            color: marquee.theme ? marquee.theme.fg : "#FAFAFA"
            font.pixelSize: marquee.px
            font.bold: marquee.bold
            font.weight: marquee.bold ? Font.Bold : Font.Normal
            elide: Text.ElideNone
            wrapMode: Text.NoWrap
            verticalAlignment: Text.AlignVCenter
        }
        // 第二份是纯视觉补位（让循环不断流），不进无障碍树。
        Text {
            x: label.implicitWidth + marquee.gap
            text: marquee.text
            color: label.color
            font: label.font
            elide: Text.ElideNone
            wrapMode: Text.NoWrap
            verticalAlignment: Text.AlignVCenter
            Accessible.ignored: true
        }
    }

    Timer {
        interval: 16
        repeat: true
        running: marquee.running
        onTriggered: {
            var now = Date.now()
            var dt = marquee._lastTs > 0 ? (now - marquee._lastTs) / 1000 : 0.016
            marquee._lastTs = now
            marquee.xOff -= marquee.speed * dt
            var period = label.implicitWidth + marquee.gap
            // 滚过一个周期就回位（加不移，避免长时间运行后浮点误差累积）
            if (marquee.xOff <= -period)
                marquee.xOff += period
        }
    }

    onTextChanged: reset()
    onWidthChanged: reset()
    onRunningChanged: { if (running) _lastTs = 0 }
    function reset() {
        xOff = 0
        _lastTs = 0
    }
}
