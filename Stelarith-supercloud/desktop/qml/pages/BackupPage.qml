// 备份页：策略 + 立刻备份 + 已有备份清单。
// 界面上必须写清：「备份成功」和「备份能恢复」是两件事。
import QtQuick 2.15
import "../arc" as Arc

Item {
    id: root
    property var th: null
    signal navigate(string key)

    QtObject {
        id: form
        property bool dirty: false
        property bool enabled: true
        property int intervalMinutes: 360
        property int keep: 30
        property bool encrypt: true
        property string remoteDir: ""
    }

    Component.onCompleted: fill()
    Connections {
        target: Backend
        function onSnapshotChanged() { if (!form.dirty) root.fill() }
    }

    function fill() {
        var b = Backend.backup || {}
        form.enabled = b.enabled !== false
        form.intervalMinutes = b.intervalMinutes === undefined ? 360 : b.intervalMinutes
        form.keep = b.keep || 30
        form.encrypt = b.encrypt !== false
        form.remoteDir = b.remoteDir || ""
    }

    function save() {
        Backend.applyConfig({
            backup: {
                enabled: form.enabled, intervalMinutes: form.intervalMinutes,
                keep: form.keep, encrypt: form.encrypt, remoteDir: form.remoteDir
            }
        })
        form.dirty = false
    }

    function fmtBytes(n) {
        if (!n || n <= 0) return "0 B"
        var u = ["B", "KB", "MB", "GB"]
        var i = 0, v = n
        while (v >= 1024 && i < u.length - 1) { v /= 1024; i++ }
        return (v >= 100 ? v.toFixed(0) : v.toFixed(1)) + " " + u[i]
    }

    function fmtTime(s) {
        if (!s) return "—"
        return String(s).replace("T", " ").replace("Z", "")
    }

    Column {
        x: 28; y: 20
        width: root.width - 56
        spacing: 14

        Arc.ArcPageHeader {
            th: root.th
            title: "备份"
            subtitle: "已有 " + (Backend.backupItems || []).length + " 份 · 加密口令是 ticketSecret"
        }

        Arc.ArcCard {
            width: parent.width
            th: root.th
            title: "备份策略"
            description: "把 data/ 下的库与流水打包；可再复制一份到另一块盘。同一个盘上的副本不算异地。"
            Column {
                width: parent.width; spacing: 8
                Row {
                    width: parent.width; spacing: 10
                    Arc.ArcCheckbox {
                        th: root.th; width: (parent.width - 10) / 2
                        text: "启用自动备份"
                        checkState: form.enabled ? 1 : 0
                        onToggled: function (v) { form.enabled = (v !== 0); form.dirty = true }
                    }
                    Arc.ArcInput {
                        th: root.th; width: (parent.width - 10) / 2
                        label: "间隔（分钟，0=关）"; text: String(form.intervalMinutes)
                        onTextEdited: function (t) { form.intervalMinutes = parseInt(t) || 0; form.dirty = true }
                    }
                }
                Row {
                    width: parent.width; spacing: 10
                    Arc.ArcInput {
                        th: root.th; width: (parent.width - 10) / 2
                        label: "保留份数"; text: String(form.keep)
                        onTextEdited: function (t) { form.keep = parseInt(t) || 1; form.dirty = true }
                    }
                    Arc.ArcCheckbox {
                        th: root.th; width: (parent.width - 10) / 2
                        text: "加密（推荐）"
                        checkState: form.encrypt ? 1 : 0
                        onToggled: function (v) { form.encrypt = (v !== 0); form.dirty = true }
                    }
                }
                Arc.ArcInput {
                    th: root.th; width: parent.width
                    label: "异地副本目录（留空=只留本地）"; text: form.remoteDir
                    placeholder: "D:\\Backup 或 \\\\nas\\share"
                    onTextEdited: function (t) { form.remoteDir = t; form.dirty = true }
                }
            }
        }

        Row {
            spacing: 10
            Arc.ArcButton {
                th: root.th; text: "立即备份"; variant: "primary"
                enabled: !Backend.busy
                onClicked: Backend.act("backup")
            }
            Arc.ArcButton {
                th: root.th; text: "保存策略"; variant: "secondary"
                enabled: !Backend.busy
                onClicked: root.save()
            }
            Arc.ArcButton {
                th: root.th; text: "刷新"; variant: "ghost"
                enabled: !Backend.busy
                onClicked: Backend.refresh()
            }
        }

        Arc.ArcCard {
            width: parent.width
            th: root.th
            title: "已有备份"
            description: "备份成功不等于能恢复：真要知道能不能用，得拿 ticketSecret 解开一次。"
            Arc.ArcTable {
                th: root.th
                width: parent.width
                height: 220
                columns: [
                    { key: "name", title: "文件" },
                    { key: "size", title: "大小", width: 100 },
                    { key: "time", title: "时间", width: 170 },
                    { key: "kind", title: "类型", width: 90 }
                ]
                emptyMessage: "还没有备份。"
                rows: {
                    var out = []
                    var xs = Backend.backupItems || []
                    for (var i = 0; i < xs.length; i++) {
                        var b = xs[i]
                        out.push({
                            name: b.name, size: root.fmtBytes(b.bytes),
                            time: root.fmtTime(b.mtime),
                            kind: String(b.name).slice(-6) === ".vault" ? "加密" : "明文"
                        })
                    }
                    return out
                }
            }
        }
    }
}
