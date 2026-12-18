import QtQuick 2.15
import "."

// 状态栏 · 收起条「组件槽区」（2026-12-16 从 IslandIdleFace.qml 拆出，纯搬家不改逻辑）
// 只负责：按 C++ 下发的 needPx 加权分宽 + 手动定位画槽 + 转发点/长按。
// 取数与状态机（_auto/miniIds/Timer/_fill）仍留在 IslandIdleFace；本件只读注入值。
// ⚠️ needPx 加权算法（先扣 24px 保底、按权重分、末槽吸收余量、Σ宽恒等于可用宽）
//    是实机踩坑修出来的，一个字都不能改。
Item {
    id: root
    property var th: null
    property bool miniRequested: false
    property real contentOpacity: 1
    property real barWidth: 0
    property real barHeight: 0
    property var slotsNow: []
    property real btnW: 18
    property real btnGap: 10
    property real btnPad: 14
    property real leftW: 176
    signal picked(int id)
    signal longPressed(int id)
    Item {
        id: slotArea
        visible: root.contentOpacity > 0.01
        enabled: root.contentOpacity > 0.5
        opacity: root.contentOpacity
        Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
        // 2026-12-13 二次修正：leftRow.width 在轻量根首帧可能还是 0（Row 的 implicitWidth
        // 依赖子项布局，求值有先后），曾把槽区起点算到 28、右界顶到 W-98 —— 日期槽就压在
        // 铃铛/工具/设置三颗按钮上，实机看是「右侧永远空白」。这里给左区一个下限常量 176
        // （星标 16 + 8 + 「星集控」39 + 8 + 身份 chip 105），真实宽度更大时取真实值。
        readonly property real _leftW: root.miniRequested ? 0 : Math.max(root.leftW, 176)
        // 收起态内边距收到 12，右界按实际三钮占用算（硬编码 96 在迷你按钮放大后会少算）。
        readonly property real _padL: root.miniRequested ? 12 : 14
        readonly property real _btnUsed: root.btnPad + root.btnW * 3 + root.btnGap * 2
        x: _padL + _leftW + _padL
        width: Math.max(0, root.barWidth - _padL - _leftW - _padL - _btnUsed - 6)
        y: 0
        height: parent.height
        clip: true
        readonly property int _n: root.slotsNow.length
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
            for (let i = 0; i < root.slotsNow.length; ++i) {
                const v = Math.max(24, Number(root.slotsNow[i].needPx) || 100)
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
                model: root.slotsNow
                delegate: IslandIdleSlot {
                    required property var modelData
                    required property int index
                    th: root.th; faceId: modelData.id !== undefined ? modelData.id : -1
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
                    onPicked: (id) => Qt.callLater(root.picked, id)
                    onLongPressed: (id) => Qt.callLater(root.longPressed, id)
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
