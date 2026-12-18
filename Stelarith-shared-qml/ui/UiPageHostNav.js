.pragma library

// UiPageHost 的纯导航计算：不持有对象引用，返回纯数据。
function indexOfId(pages, id) {
    for (var i = 0; i < pages.length; i++) if (pages[i].id === id) return i
    return -1
}

function titleOf(pages, i) { return (i >= 0 && i < pages.length) ? (pages[i].title || "") : "" }
function iconOf(pages, i)  { return (i >= 0 && i < pages.length) ? (pages[i].icon || "") : "" }

function navModel(pages, currentIndex) {
    var out = []
    for (var i = 0; i < pages.length; i++) {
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

function navIndexOf(pages, id, currentIndex) {
    var m = navModel(pages, currentIndex)
    for (var i = 0; i < m.length; i++) if (m[i].id === id) return i
    return -1
}