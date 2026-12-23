import QtQuick
// 状态栏 · 组件渲染宿主（2026-11-07 · ClassIsland「容器树」的 QML 侧）
// ── 它干什么 ────────────────────────────────────────────────────
//   递归渲染一个节点的子树：
//     component → 按 typeId 从注册表拿到文件名，LoadServer 实例化，按 propBinding 传参
//     container → 交给 IslandContainerView 按 kind 摆布局，它内部再递归回本组件
//   容器可嵌套，递归天然成立。
// ── 为什么不用 Repeater 而用递归组件 ─────────────────────────────
//   节点树是「行 → 容器 → 组件」多层结构，Repeater 只有一层；嵌套 Repeater 在 Qt 6 下
//   有已知的 delegate 身份不稳问题（2026-11-07「六面全空」事故：Qt 6 静默跳过整条
//   delegate 且不报错）。递归自引用组件是 QML 里表达树的标准做法。
//
// ── 为什么传参要查注册表而不是写死 ──────────────────────────────
//   现有 9 个面组件的入参各不相同（IslandTodayPage 要 dash、IslandMediaFace 要
//   title/artist/dur/…、IslandAutomationFace 要 automationRef + bridgeRef）。
//   在 Host 里写 `if (typeId === "media")` 就等于把类型知识搬进 QML ——
//   以后加一个组件就得改这个文件，那正是要消灭的耦合。
//   改由 C++ 注册表声明 `hostProps` + `propBinding`，Host 只管照单注入。
//   ⚠️ 属性名写错 = QML 给不存在的属性赋值 = **静默失败、组件空白且不报错**。
//   注册表侧的逐字核对由 `_island_board_probe` B2 组锁住。
Item {
    id: host
    // ── 入参 ───────────────────────────────────────────────────
    /** 待渲染节点（JSON：{kind, typeId|containerKind, props, children}）。 */
    property var node: null
    /** 该节点所在行号（递归时不变，供子节点回调编辑用）。 */
    property int rowIndex: 0
    /** 该节点路径（递归时追加下标）。 */
    property var path: []
    /** 主题令牌（由 IslandRoot 逐层传下来，不让子组件自己找主题）。 */
    property var th: null
    /** 组件库（C++ `board.catalog`）：typeId → qmlSource / hostProps / propBinding。 */
    property var registry: []
    // ── 宿主侧动态数据（由 IslandRoot 注入；管理端没有的项为 null）──
    property var bridge: null         // islandBridge：系统音量/通知黑名单/批注
    property var dashboard: null      // 今日课表数据
    property var mediaState: null     // {title,artist,dur,pos,timeText,next}
    property var dateInfo: null       // panelSource.dateInfo()
    property var countdownInfo: null  // panelSource.countdownInfo()
    property var weatherInfo: null    // panelSource.weatherInfo()
    property var automationRef: null  // 自动化引擎
    // ⚠️ 不要把 contentLoader 写成 `anchors.centerIn: parent`：
    // 那会形成「Host 的尺寸 ← Loader 的 item 尺寸 ← Loader 要在 Host 里居中定位」
    // 的循环依赖，Qt 解成 0×0 —— 对象树里组件齐全、文字齐全，**一像素都不画**，
    // 且 QML 一句错不报（2026-11-07 渲染探针抓到的第四个"静默全空"根因：
    // 抓图里只剩背景色 + 容器标题，组件区空白）。
    // 正解：Host 自己算尺寸，Loader 用 anchor.fill 填满，谁也不必等谁。
    // 2026-11-09（用户 m05666「组件字看不见，重叠了」）：光把量到的尺寸写进
    // width/height **不够** —— 父级 Row/Flow 定位子项读的是 implicitWidth，
    // 且只有 implicitWidth 变化才会触发重新排布。旧版这里绑的是 item 的
    // implicitWidth（多数面组件根级是 0），于是每个宿主在父级眼里都宽 0，
    // 全叠在 x=0；Timer 把 width 撑到 200~520 也不重排 ⇒ 内容互相压字。
    // 正解：Timer 量完把尺寸发布到 sizeSync，本绑定读它，父级才排得开。
    // ⚠️ measuredW <= 1 = 这个组件当前没量到内容（探针没注入 bridge/dashboard，
    // 或面本身就是空态）。这时**回落 0**，让上层 nodeBox 走 60px 兜底 —— 若把 1
    // 发布上去，nodeBox 会跟着缩成 1px，内容被裁光（2026-11-09 实测全黑帧）。
    implicitWidth: host.shown ? (sizeSync.measuredW > 1 ? sizeSync.measuredW : 0)
                              : (placeholder.visible ? placeholder.implicitWidth : 0)
    implicitHeight: host.shown ? (sizeSync.measuredH > 1 ? sizeSync.measuredH : 0)
                               : (placeholder.visible ? placeholder.implicitHeight : 0)
    // 通用组件模板（2026-12-16）：透明度 0..100 → 0..1（C++ 已夹紧，这里只换算）。
    opacity: host.opacityF
    // Host 的尺寸**直接**取 item 的隐式尺寸（不经 implicit→width 那条绑定链：
    // Loader 用 anchors.fill 填满 Host，Host 又反向等 Loader.item 的尺寸，
    // 两段绑定互相等 ⇒ 解成 0×0）。
    // Host 直接当 Loader 用：size = item 的 implicit（Loader 自己做尺寸换算），
    // 且**不设 anchors.fill**（fill 会反过来把 item 压成 Host 的尺寸，闭环）。
    // ── 尺寸同步 ────────────────────────────────────────────────
    // Qt 6 的 `Loader.item` 没有 NOTIFY：直接绑 `width: contentLoader.item.width`
    // **不会**在异步加载完成后重算，Host 会永远停在上一次的 0×0。
    // 而且 item 刚创建那一拍 implicitWidth 还没算完（内部 Layout/anchors 要等一轮
    // polish），当场读会拿到 0 —— 再叠一层"读到 0 又写回 0"的死循环。
    // 所以：onLoaded 之后推迟一拍（Timer 0）再读，读到非 0 就写死尺寸。
    QtObject {
        id: sizeSync
        property var it: null
        property real measuredW: 0
        property real measuredH: 0
    }
    Timer {
        interval: 0
        repeat: false
        running: sizeSync.it !== null
        onTriggered: {
            var it = sizeSync.it
            sizeSync.it = null
            if (!it) return
            // ⚠️ 不能用 `it.implicitWidth`：库里只有 IslandClock 声明了根级 implicit，
            // 其余面（今日课表/倒计时/媒体/批注/设置）原本是被塞进 IslandRoot 的固定槽位、
            // 由外面给 width/height 的，根级 implicitWidth 恒为 0。
            // 用 childrenRect（子项包围盒）对任何组件都成立，且子项自己会算好尺寸。
            var w = it.childrenRect.width
            var h = it.childrenRect.height
            if (w <= 0) w = it.implicitWidth
            if (h <= 0) h = it.implicitHeight
            sizeSync.measuredW = Math.max(1, w) * host.scaleF
            sizeSync.measuredH = Math.max(1, h) * host.scaleF
            host.width = sizeSync.measuredW
            host.height = sizeSync.measuredH
        }
    }
    /** 节点参数（scale/对齐/字体…）。缺省 100%。 */
    readonly property var props: (node && node.props) ? node.props : ({})
    readonly property real scaleF: {
        var s = props.scale
        if (!s) return 1.0
        // 与岛组件缩放同口径：80..140 百分比，越界夹紧
        return Math.max(0.8, Math.min(1.4, s / 100.0))
    }
    // 通用组件模板显示设置（2026-12-16）：启用/隐藏 → shown；透明度 → opacityF；
    // 未启用/隐藏时显示「空占位」（placeholder 文案，缺省「已隐藏」）。
    readonly property bool shown: props.enabled !== false && props.visible !== false
    readonly property real opacityF: {
        var o = props.opacity
        if (o === undefined || o === null) return 1.0
        return Math.max(0.0, Math.min(1.0, o / 100.0))
    }
    readonly property string placeholderText:
        (props.placeholder !== undefined && props.placeholder !== null && String(props.placeholder) !== "")
            ? String(props.placeholder) : "已隐藏"
    /** 在注册表里找类型条目；找不到返回 null（**不回落成别的组件**）。 */
    function regEntry(typeId) {
        for (var i = 0; i < registry.length; ++i)
            if (registry[i].typeId === typeId) return registry[i]
        return null
    }
    /** 源名 → 宿主任上的实际值。不认识的源名返回 undefined。 */
    function hostValue(srcName) {
        // 2026-11-07：主题也走注入（IslandClock 把令牌叫 theme 而不是 th，
        // 只靠下面那句 `it.th = host.th` 会静默跳过它 ⇒ 时钟整块空白）
        if (srcName === "theme") return host.th
        if (srcName === "bridge") return host.bridge
        if (srcName === "dashboard") return host.dashboard
        if (srcName === "mediaState") return host.mediaState
        if (srcName === "dateInfo") return host.dateInfo
        if (srcName === "countdownInfo") return host.countdownInfo
        if (srcName === "weatherInfo") return host.weatherInfo
        if (srcName === "automationRef") return host.automationRef
        return undefined
    }
    // 通用组件模板 · 空占位（未启用/隐藏时替代组件本体，不加载 QML）。
    Text {
        id: placeholder
        visible: !host.shown
        anchors.centerIn: parent
        text: host.placeholderText
        font.pixelSize: 12
        color: (host.th && host.th.textMuted) ? host.th.textMuted : "#8a8a8a"
    }
    Loader {
        id: contentLoader
        visible: host.shown
        // 填满 Host（Host 的尺寸已由上面的 Timer 按 childrenRect 定好，
        // 这条 fill 不会再形成闭环：Host 不再等 Loader 的 item）。
        anchors.fill: parent
        scale: host.scaleF
        transformOrigin: Item.Center
        source: {
            if (!host.node) return ""
            if (!host.shown) return ""
            if (host.node.kind === "container") return "IslandContainerView.qml"
            if (host.node.kind !== "component") return ""
            var e = host.regEntry(host.node.typeId)
            // 找不到类型 ⇒ 空（不加载、不回落）。真正该不该显示已由 C++ 侧过滤过，
            // 这里空着只是防御 C++ 与 QML 之间的一次竞态。
            return e ? (e.qmlSource || "") : ""
        }
        onLoaded: {
            var it = contentLoader.item
            if (!it) return
            // ⚠️ Qt 6：`Loader.item` 没有 NOTIFY 信号，把 Host 尺寸绑到 item 上
            // **不会**在异步加载完成时重新求值 —— 结果是 Host 永远 0×0，
            // 组件不画、Row 也量不到它（整行看起来只有第一个有尺寸的）。
            // 已在 layout 之后显式给一次尺寸，绕开"不可绑定属性"这条坑。
            sizeSync.it = it
            var e = host.node && host.node.kind === "component" ? host.regEntry(host.node.typeId) : null
            if (!e) return
            // th 是所有组件共通的第一入参
            if (it.th !== undefined) it.th = host.th
            // 按注册表声明的契约逐项注入。
            // ⚠️ 用 `it[name] !== undefined` 判存在：给不存在的属性赋值在 QML 里
            // 会静默失败（不抛错、不告警），表现为组件空白——最贵的调试形态。
            var binding = e.propBinding || {}
            for (var i = 0; i < e.hostProps.length; ++i) {
                var src = e.hostProps[i]
                var targets = binding[src]
                if (!targets) continue
                var v = host.hostValue(src)
                if (v === undefined || v === null) continue   // 宿主没有这项：不注入，组件自己兜底
                for (var k = 0; k < targets.length; ++k) {
                    var prop = targets[k]
                    if (it[prop] === undefined) continue      // 该组件没有这个属性：跳过而不是硬塞
                    // mediaState 是对象，要拆成它自己的 6 个独立属性
                    if (src === "mediaState" && typeof v === "object") it[prop] = v[prop]
                    else it[prop] = v
                }
            }
        }
    }
}
