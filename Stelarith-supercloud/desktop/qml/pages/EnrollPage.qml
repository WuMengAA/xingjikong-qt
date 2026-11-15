// 接入设备页：签发凭证 + 已签发表。
// 签发走 Backend.enrollIssue(...)（Python CLI 同一真源），不在这里自己生成码。
import QtQuick 2.15
import "../arc" as Arc

Item {
    id: root
    property var th: null
    signal navigate(string key)

    Connections {
        target: Backend
        function onEnrollIssued(code) { root.freshCode = code }
    }

    readonly property var items: Backend.enrollItems
    readonly property var sum: Backend.enrollSummary

    property string eLabel: ""
    property string eKind: "device"
    property int eUses: 1
    property int eTtl: 72
    property string freshCode: ""

    readonly property var tableColumns: [
        { key: "label", title: "标签" },
        { key: "code", title: "凭证码" },
        { key: "status", title: "状态", width: 90 },
        { key: "used", title: "用", width: 70 },
        { key: "expiresAt", title: "有效期", width: 150 }
    ]

    // snapshot 的 items 是 [{id,code,label,status,used,maxUses,expiresAt,...}]，
    // 这里只做显示层翻译（状态中文、时间截短），不改动真源数据。
    readonly property var tableRows: {
        var out = []
        for (var i = 0; i < root.items.length; i++) {
            var it = root.items[i]
            var st = it.status === "active" ? "可用"
                   : it.status === "usedup" ? "用完"
                   : it.status === "expired" ? "过期"
                   : it.status === "revoked" ? "作废" : it.status
            var use = String(it.used) + (it.maxUses ? "/" + it.maxUses : "")
            var exp = it.expiresAt ? String(it.expiresAt).replace("T", " ").replace("Z", "") : "不过期"
            out.push({ label: it.label, code: it.code, status: st, used: use, expiresAt: exp, id: it.id })
        }
        return out
    }

    Column {
        x: 28; y: 20
        width: root.width - 56
        spacing: 14

        Arc.ArcPageHeader {
            th: root.th
            title: "接入设备"
            subtitle: "共 " + (root.sum.total || 0) + " 张 · 可用 " + (root.sum.active || 0) +
                      " · 已核销 " + (root.sum.devices || 0) + " 台"
        }

        Arc.ArcCard {
            width: parent.width
            th: root.th
            title: "签发凭证"

            Column {
                width: parent.width
                spacing: 8
                Arc.ArcInput {
                    th: root.th; width: parent.width
                    label: "标签（写给自己看）"; placeholder: "高一(3)班 讲台机"
                    text: root.eLabel
                    onTextEdited: function (t) { root.eLabel = t }
                }
                Row {
                    width: parent.width
                    spacing: 10
                    Arc.ArcSelect {
                        id: _kind
                        th: root.th; width: (parent.width - 20) / 2
                        label: "类型"
                        options: [ { value: "device", label: "单机（一台用一次）" },
                                   { value: "batch", label: "批量（多次可用）" } ]
                        value: "device"
                        onActivated: function (v) { root.eKind = v }
                    }
                    Arc.ArcInput {
                        th: root.th; width: (parent.width - 20) / 4
                        label: "次数（0=不限）"; text: String(root.eUses)
                        onTextEdited: function (t) { root.eUses = parseInt(t) || 0 }
                    }
                    Arc.ArcInput {
                        th: root.th; width: (parent.width - 20) / 4
                        label: "有效小时（0=不过期）"; text: String(root.eTtl)
                        onTextEdited: function (t) { root.eTtl = parseInt(t) || 0 }
                    }
                }
                Row {
                    spacing: 10
                    Arc.ArcButton {
                        th: root.th; text: "签发"; variant: "primary"
                        enabled: !Backend.busy
                        onClicked: Backend.enrollIssue(root.eLabel, root.eKind, root.eUses, root.eTtl)
                    }
                    Arc.ArcButton {
                        th: root.th; text: "刷新列表"; variant: "secondary"
                        enabled: !Backend.busy
                        onClicked: Backend.refresh()
                    }
                }
                Text {
                    renderType: Text.NativeRendering; font.family: "Microsoft YaHei"
                    visible: root.freshCode !== ""
                    text: "刚签发：" + root.freshCode + "　（抄下来 / 打印；装机包到网页控制台下载）"
                    color: root.th.c("Success")
                    font.pixelSize: root.th.design("TypeBase")
                }
            }
        }

        Arc.ArcCard {
            width: parent.width
            th: root.th
            title: "已签发"
            description: "凭证可限次、可过期、可作废；不作废等于把门一直开着。"

            Arc.ArcTable {
                th: root.th
                width: parent.width
                columns: root.tableColumns
                rows: root.tableRows
                emptyMessage: "还没有签发过任何凭证。"
                onRowActivated: function (idx) {
                    var it = root.items[idx]
                    if (it && it.status === "active") {
                        Backend.enrollRevoke(it.id)
                    }
                }
            }
            Text {
                renderType: Text.NativeRendering; font.family: "Microsoft YaHei"
                text: "点一行「可用」的凭证即可作废。装机包（bat / agent.env）由网页控制台生成，桌面端不重复实现下载。"
                color: root.th.c("TextMuted")
                font.pixelSize: root.th.design("TypeSM")
                wrapMode: Text.Wrap
                width: parent.width
            }
        }
    }
}
