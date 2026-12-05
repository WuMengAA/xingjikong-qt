import QtQuick

// 整屏页宿主（U5 · 「两端同 shell」的**页**扩展面）
//
// 与 `UiPanelHost` 同构，区别只在装的东西：前者装浮层（同时最多一个，按需建、开关即显隐），
// 本件装整屏页（同时只显示一个，**其余页保留实例** —— 切回来状态还在）。
//
// 契约（ui/UiContract.js）：
//   · 声明 `surfaces: ["page"]` + `entry`（缺 entry 会被 `validate` 报错）
//   · entry 根对象自己 `anchors.fill: parent`，并声明 `property var ctx` 收上下文
//   · ctx 字段 = `CTX_FIELDS`：window / theme / registry / host / scope / open / close /
//     closePanels（host 是本页宿主；open/close 转发给 panelHost）
//   · ⚠️ entry 别在 `Component.onCompleted` 里读 `ctx`：本件用 createObject 注入属性所以
//     安全；若改用 Loader 则 onLoaded 晚于 onCompleted。
//
// 用法：UiPageHost { registry: reg; scope: "viewer"; window: root; panelHost: panelHostRef }
Item {
    id: pageHost

    // ── 输入 ──────────────────────────────────────────────────
    property var registry
    property var theme
    property string scope: "viewer"
    property var window: null
    property var panelHost: null
    // entry 相对此目录解析（默认＝共享 ui 目录，与 UiPanelHost 同款）
    property url entryBase: Qt.resolvedUrl(".")

    /** 只建当前页（省启动开销）。代价：首次切页有延迟、页的 `Component.onCompleted`
     *  时点被推迟 —— 页里若在那儿做订阅/初始化要留意。默认 false＝全部预建，
     *  与现状 `StackLayout` 三页全建**同语义**（零行为差异）。 */
    property bool lazy: false

    property int currentIndex: 0

    // ── 派生（按 order 升序；顺序即导航顺序）────────────────────
    // ⚠️ 绑定里显式触达 `registry.items` / `registry.env`：`navItems()` 是函数调用，
    //    QML 的依赖追踪看不进函数内部，不这样写的话声明清单变了本属性不会重算。
    readonly property var pages: {
        if (!registry) return []
        // 显式触达 navItems() 的输入，避免 QML 看不进函数内部而漏依赖。
        // 不要读 registry.env：env 是每次求值新建的 JS 对象，按对象身份跟踪会形成
        // UiPageHost.pages 的绑定环；scope/permissions/capabilities 才是稳定输入。
        var _itemsDep = registry.items
        var _scopeDep = registry.scope
        var _permDep = registry.permissions
        var _capsDep = registry.capabilities
        return registry.navItems()
    }
    readonly property int count: pages.length
    readonly property var currentPage:
        (currentIndex >= 0 && currentIndex < count) ? pages[currentIndex] : null
    readonly property string currentId: currentPage ? currentPage.id : ""

    signal pageChanged(string id, int index)

    // ── 页容器 ────────────────────────────────────────────────
    // 每页一个实例，全部铺满；只显示 currentIndex 那个。
    // ⚠️ 面板宿主应与本宿主**平级且 z 更高** —— 页是底、弹窗是浮层。
    Item {
        id: pageArea
        anchors.fill: parent
    }

    property var _cache: ({})
    property var _ids: []          // 已建实例的 id（按 pages 顺序）

    function _entryUrl(p) {
        var s = entryBase.toString()
        if (s.length > 0 && s.charAt(s.length - 1) !== "/") s += "/"
        return s + p.entry
    }

    // 2026-11-22（侧载）：ctx 带「当前声明」，通用宿主据此知道渲染哪个插件页。
    function _ctx(i) {
        if (i === undefined) i = currentIndex
        var cur = (i >= 0 && i < count) ? pages[i] : null
        return {
            theme: theme,
            pageId: cur ? cur.id : "",
            pluginPageId: cur && cur.pluginPageId ? cur.pluginPageId : "",
            window: window,
            registry: registry,
            host: pageHost,
            scope: scope,
            open:        function (id, args) { return panelHost ? panelHost.open(id, args) : false },
            close:       function () { return panelHost ? panelHost.closeAll() : false },
            closePanels: function () { return panelHost ? panelHost.closeAll() : false },
            // 页之间的跳转：页里也能自己切页（例如"去设置"按钮）
            goTo:     function (i) { return pageHost.goTo(i) },
            goToId:   function (id) { return pageHost.goToId(id) }
        }
    }

    function _build(i) {
        var p = pages[i]
        if (!p) return null
        if (!p.entry) { console.log("[UiPageHost] 声明无 entry：", p.id); return null }
        if (_cache[p.id]) return _cache[p.id]
        var url = _entryUrl(p)
        var comp = Qt.createComponent(url, Component.PreferSynchronous)
        if (comp.status !== Component.Ready) {
            console.log("[UiPageHost] entry 解析失败：", url, comp.errorString())
            return null
        }
        // 用 createObject 注入 ctx（而不是 Loader + onLoaded），
        // 免得 entry 的 Component.onCompleted 早于 onLoaded 拿不到 ctx。
        var it = comp.createObject(pageArea, { "ctx": _ctx(i) })
        if (!it) { console.log("[UiPageHost] 实例化失败：", url); return null }
        it.visible = false
        _cache[p.id] = it
        _ids.push(p.id)
        return it
    }

    function _buildAll() {
        if (!registry) return
        for (var i = 0; i < count; i++) _build(i)
        _sync()
    }

    /**
     * 只让 currentIndex 那页可见（其余保留实例、只是隐藏）。
     *
     * ⚠️ 2026-10-31 修「页面叠在一起」：原实现只遍历**当前** pages，而 _buildAll()
     * 只建不销毁 ⇒ 清单重算时被移出的实例仍 visible=true，永久叠在上层
     *（实测：切到第 2 页后移出清单 ⇒ 子项 2→3、可见数 1→2）。修法：遍历 _cache 全
     * 部实例补齐隐藏，再销毁不在清单里的。
     */
    function _sync() {
        var live = {}
        for (var i = 0; i < count; i++) live[pages[i].id] = true
        // 先全隐藏再点亮当前：保证中途不会两页同时可见
        for (var id in _cache) if (_cache[id].hasOwnProperty("visible")) _cache[id].visible = false
        if (currentIndex >= 0 && currentIndex < count) {
            var cur = _cache[pages[currentIndex].id]
            if (cur && cur.hasOwnProperty("visible")) cur.visible = true }
        // 销毁已不在清单里的实例（QML 动态对象必须显式 destroy，否则泄漏）
        for (var deadId in _cache) {
            if (live[deadId]) continue
            var dead = _cache[deadId]; delete _cache[deadId]
            var k = _ids.indexOf(deadId); if (k >= 0) _ids.splice(k, 1)
            if (dead) dead.destroy()
        }
    }

    // 2026-12-02（用户点单：闪烁 + CPU）：navItems() 每次求值都返回新数组，pages 一"变"
    // 就 _buildAll() → _sync() 全量重建/切 visible ⇒ 页面闪烁 + CPU 空转。
    // 这里按 id/title 签名去重：清单内容没变就跳过重建，只走 _sync() 保可见性。
    property string _builtKey: ""

    function _rebuildIfNeeded() {
        var k = ""
        for (var i = 0; i < count; i++) k += pages[i].id + "|" + pages[i].title + "|" + pages[i].icon + ";"
        if (k === _builtKey) { _sync(); return }
        _builtKey = k
        // 2026-12-06（用户实测「开设置面板卡到鼠标都动不了」）：lazy 原先只在
        // onCurrentIndexChanged 里判 —— 首次 _buildAll() 照旧把**全部**页同步建出来
        // （createComponent PreferSynchronous + createObject），lazy:true 等于没生效。
        // 现在 lazy 档首建也只建当前页，其余页等切过去再建（建过的仍保留实例）。
        if (lazy) { _build(currentIndex); _sync() } else { _buildAll() }
    }

    onPagesChanged: _rebuildIfNeeded()
    Component.onCompleted: _rebuildIfNeeded()

    onCurrentIndexChanged: {
        if (lazy) _build(currentIndex)
        _sync()
        pageChanged(currentId, currentIndex)
    }

    // ── 导航 API（给导航栏/快捷键用）───────────────────────────
    function goTo(i) {
        if (i >= 0 && i < count) { currentIndex = i; return true }
        return false
    }
    function goToId(id) {
        var i = indexOfId(id)
        if (i >= 0) { currentIndex = i; return true }
        return false
    }
    function indexOfId(id) {
        for (var i = 0; i < count; i++) if (pages[i].id === id) return i
        return -1
    }
    function titleOf(i) { return (i >= 0 && i < count) ? (pages[i].title || "") : "" }
    function iconOf(i)  { return (i >= 0 && i < count) ? (pages[i].icon || "") : "" }
    function next() { return goTo(currentIndex + 1) }
    function prev() { return goTo(currentIndex - 1) }

    /** 导航栏模型：哪些页上导航、现在停在第几页，一次性给出（消费方不用自己算）。
     *  nav === false 的页**不进导航但仍可 goToId** —— 那是"隐藏在导航里"，不是"删页"
     *  （2026-11-08 用户红批注：底导航去掉「自检」「时段」，页本身还要留，设置页有入口）。 */
    function navModel() {
        var out = []
        for (var i = 0; i < count; i++) {
            if (pages[i].nav === false) continue
            out.push({
                index: i,
                id: pages[i].id,
                title: pages[i].title,
                icon: pages[i].icon,
                current: i === currentIndex
            })
        }
        return out
    }

    /** 当前页在导航里的位置（-1 = 当前页不上导航，如自检/时段 —— 此时导航不高亮任何格）。 */
    function navIndexOf(id) {
        var m = navModel()
        for (var i = 0; i < m.length; i++) if (m[i].id === id) return i
        return -1
    }

    /** 已建实例的 id（自检/日志用）。 */
    function instantiatedIds() { return _ids.slice() }

    /** 取某页实例（没有就按需建）。给"先把数据灌进页、再切过去"的路径用。 */
    function item(id) { return _cache[id] ? _cache[id] : _build(indexOfId(id)) }
}
