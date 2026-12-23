import QtQuick

// 状态栏 · 看板形态（2026-11-07 · ClassIsland 非 UI 高仿第三形态 "board"）
//
// ── 它解决什么 ──────────────────────────────────────────────
// 原有展开态只有两种形态（`islandLayout.direction`）：
//   carousel = 一次一屏轮播；tiled = 所有面缩小平铺。
// 两种都是「一排面」，而 ClassIsland 的主界面是**多行 × 组件 × 四型容器**。
// 本组件把 C++ `IslandBoardModel` 的行树渲染出来：
//   每个 row → 一行；行内每个节点 → 一个 IslandContainerView。
//   散放组件在 C++ 里就是「没有容器的节点」，这里包成单元素 stack 复用同一套渲染，
//   避免为"散放"再写一份视觉代码（两份一定会漂移）。
//
// ── 为什么不直接改 fpFlick ────────────────────────────────
// carousel / tiled 是用户 10-28、11-03 两次明确裁决要的形态。加新形态 ≠ 能替用户
// 把旧形态删掉。所以做成第三个合法值 "board" 并存，默认仍是 carousel（老机器零变化）。
//
// ── 行数约束 ────────────────────────────────────────────────
// IslandRoot.qml 已顶门禁线（3220/3220，只降不升），所以渲染逻辑必须落在本文件，
// IslandRoot 里只留一行装配。
//
// ── 静默全空防护（本月血泪）────────────────────────────────
// ① 一律 `.slice()` 成真 Array：QVariantList 过来是 V4ReferenceObject 数组，
//    Repeater 拿它建模会**静默建 0 个 delegate**。
// ② 只有一层 Repeater（扁平化已在 C++ `flatRow` 做过），不用嵌套 Repeater。
// ③ 尺寸从内容量（childrenRect/implicit），不让父子互等领域成 0×0。
Item {
    id: view
    /** 主题令牌（宿主 th）。 */
    property var th: null
    /** 组件库目录（C++ `board.catalog`），透传给容器 → Host。 */
    property var registry: []
    /** 宿主侧动态数据（与 IslandComponentHost 同名同义，逐层透传）。 */
    property var bridge: null
    property var dashboard: null
    property var mediaState: null
    property var dateInfo: null
    property var countdownInfo: null
    property var weatherInfo: null
    property var automationRef: null

    readonly property var board: (typeof islandBoard !== "undefined" && islandBoard !== null)
                                 ? islandBoard : null
    readonly property int rowsN: board ? board.count : 0

    // 2026-11-07：宿主数据默认自己从 context property 取（都是已注入的），
    // 宿主只传 th / bridge / mediaState。这样 IslandRoot 那边装配只需 3 行 ——
    // 它在门禁线上，每个属性一行都是在挤别人的行。
    readonly property var _dateInfo: dateInfo !== null ? dateInfo
        : ((typeof panelSource !== "undefined" && panelSource) ? panelSource.dateInfo() : ({}))
    readonly property var _countdownInfo: countdownInfo !== null ? countdownInfo
        : ((typeof panelSource !== "undefined" && panelSource) ? panelSource.countdownInfo() : ({}))
    readonly property var _weatherInfo: weatherInfo !== null ? weatherInfo
        : ((typeof panelSource !== "undefined" && panelSource && panelSource.weatherInfo) ? panelSource.weatherInfo() : ({}))
    readonly property var _registry: (registry && registry.length > 0) ? registry
        : ((typeof islandBoard !== "undefined" && islandBoard) ? islandBoard.catalog : [])

    // mediaState 宿主不传时自己从 bridge 拼（bridge 是 context property，本组件直接用）。
    // 为什么不在 IslandRoot 里拼：那边顶门禁线，一行对象字面量等于挤掉别人的行。
    // 属性名严格照 island_bridge.h:122-126（mediaTitle/mediaElapsedMs/mediaTotalMs/
    // mediaNextTitle）—— 写错名字 QML 静默给 undefined，组件空白且不报错。
    readonly property var _mediaState: mediaState !== null ? mediaState : (
        (typeof bridge !== "undefined" && bridge) ? ({
            title: bridge.mediaTitle,
            artist: "",
            dur: bridge.mediaTotalMs,
            pos: bridge.mediaElapsedMs,
            timeText: "",
            next: bridge.mediaNextTitle
        }) : null)

    // 竖向滚动：行数可能超过岛高（老师会一直加行）
    Flickable {
        id: flick
        anchors.fill: parent
        anchors.margins: 4
        clip: true
        contentWidth: width
        contentHeight: col.implicitHeight
        boundsBehavior: Flickable.StopAtBounds
        flickableDirection: Flickable.VerticalFlick

        Column {
            id: col
            width: flick.width
            spacing: 8

            Repeater {
                model: view.rowsN

                delegate: Item {
                    id: rowBox
                    required property int index

                    // 一行 = 若干节点横排；行高由内容撑开（不拍固定值，否则加高组件被裁）
                    // 2026-11-08：显式读 count（NOTIFY boardChanged），保证规则/拖拽变更后
                    // 重算扁平表 —— 与设置页 IslandBoardRowItem.qml:45 同一口径。
                    readonly property var flat: (view.board && view.board.count > rowBox.index)
                        ? view.board.flatRow(rowBox.index).slice() : []
                    readonly property string rowLabel: view.board
                        ? (rowBox.index === view.board.primaryRow ? "主行" : "") : ""

                    width: col.width
                    height: Math.max(26, nodeFlow.implicitHeight)

                    Column {
                        width: rowBox.width
                        spacing: 2

                        // 「主行」角标：CI 的语义是提醒优先在这一行发出，属于必须能一眼看出的状态
                        Text {
                            text: rowBox.rowLabel
                            visible: text !== ""
                            color: view.th ? view.th.accent : "#2F6BFF"
                            font.pixelSize: 10
                        }

                        // 2026-11-09（用户 m05666「组件字看不见，重叠了」）：
                        // 每个节点独占一整行。Face 组件是按 200~520px 固定槽位
                        // 设计的，实测宽（72/64/1…）远小于它们自己的内容宽；
                        // Row/Flow 把 5 个塞进一行，内容必然横向溢出互相压字。
                        // 独占整行 = 结构上零重叠、每个组件都有完整画布。
                        // 岛展开画布本就是纵向可滚（外层 Flickable），多几行不裁内容。
                        Column {
                            id: nodeFlow
                            width: rowBox.width
                            spacing: 8

                            Repeater {
                                model: rowBox.flat

                                delegate: Item {
                                    id: nodeBox
                                    required property var modelData

                                    // 2026-11-08 第四批：显隐由 C++ flatRow 算好（node.props.hideRule
                                    // 走 island_rules::eval）。QML 只绑 visible，不 eval、不拼 JSON（§10.9）。
                                    // 隐藏不删节点（CI 语义）；宽高一并归零，Row 不留空位。
                                    readonly property bool nodeVisible:
                                        (modelData && modelData.visible !== undefined) ? modelData.visible : true
                                    visible: nodeBox.nodeVisible

                                    readonly property bool isContainer:
                                        !!(modelData && modelData.isContainer === true)
                                    // 真节点取自 `raw`（JSON 快照）；`node` 键只是给人看的类型名
                                    readonly property var rawNode:
                                        modelData && modelData.raw ? modelData.raw : null
                                    // 散放节点包成单元素 stack —— 只为复用渲染，不改变数据
                                    readonly property var asContainer:
                                        nodeBox.isContainer ? nodeBox.rawNode : ({
                                            kind: "container",
                                            containerKind: "stack",
                                            props: ({}),
                                            children: nodeBox.rawNode ? [nodeBox.rawNode] : []
                                        })

                                    // 尺寸先按内容量；容器自己没尺寸时给个兜底宽度，
                                    // 否则宽度 0 ⇒ 一个字都画不出来（本月第 N 次同一个坑）
                                    implicitWidth: cv.implicitWidth > 0 ? cv.implicitWidth : 60
                                    implicitHeight: cv.implicitHeight > 0 ? cv.implicitHeight : 26
                                    // 整行宽 = 组件拿到完整画布；高度仍由内容撑开。
                                    width: nodeBox.nodeVisible ? rowBox.width : 0
                                    height: nodeBox.nodeVisible
                                            ? Math.max(26, nodeBox.implicitHeight) : 0

                                    IslandContainerView {
                                        id: cv
                                        anchors.fill: parent
                                        th: view.th
                                        rowIndex: rowBox.index
                                        node: nodeBox.asContainer
                                        path: modelData && modelData.path
                                              ? modelData.path.slice() : []
                                        registry: view._registry
                                        bridge: view.bridge
                                        dashboard: view.dashboard
                                        mediaState: view._mediaState
                                        dateInfo: view._dateInfo
                                        countdownInfo: view._countdownInfo
                                        weatherInfo: view._weatherInfo
                                        automationRef: view.automationRef
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // 看板为空（用户删光了所有行）：给一句人话，别给一整块黑
    Text {
        anchors.centerIn: parent
        visible: view.rowsN === 0
        text: "看板是空的"
        color: view.th ? view.th.sub : "#888888"
        font.pixelSize: 13
    }
}
