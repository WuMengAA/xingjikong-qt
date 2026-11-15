// 网络与域名：把「监听地址」与「对外地址」并排，中间写清为什么它们不一样。
// 保存走 Backend.applyConfig(patch)，与网页控制台 /api/super/config 同一合并函数。
//
// form 是一个共享 QtObject（var 引用语义）：所有输入框直接改它，
// RelayCard 也拿同一个引用 —— 不搞双向绑定、不搞信号回写，改一处即全场可见。
import QtQuick 2.15
import "../arc" as Arc
import "." as Pages

Item {
    id: root
    property var th: null
    signal navigate(string key)

    QtObject {
        id: form
        property bool dirty: false
        property string bindHost: ""
        property int bindPort: 0
        property string publicBase: ""
        property bool behindProxy: false
        property string trusted: ""
        property bool tlsEnabled: false
        property string tlsMode: "files"
        property string certFile: ""
        property string keyFile: ""
        property bool udpEnabled: true
        property int udpPort: 0
        property bool tcpEnabled: true
        property int tcpPort: 0
    }

    Component.onCompleted: fill()
    Connections {
        target: Backend
        function onSnapshotChanged() { if (!form.dirty) root.fill() }
    }

    function fill() {
        var n = Backend.network || {}
        var t = Backend.tls || {}
        var r = Backend.relay || {}
        form.bindHost = n.bindHost || ""
        form.bindPort = n.bindPort || 0
        form.publicBase = n.publicBase || ""
        form.behindProxy = n.behindProxy === true
        form.trusted = (n.trustedProxies || []).join(", ")
        form.tlsEnabled = t.enabled === true
        form.tlsMode = t.mode || "files"
        form.certFile = t.certFile || ""
        form.keyFile = t.keyFile || ""
        form.udpEnabled = r.udpEnabled === true
        form.udpPort = r.udpPort || 0
        form.tcpEnabled = r.tcpEnabled === true
        form.tcpPort = r.tcpPort || 0
    }

    function save(restart) {
        Backend.applyConfig({
            network: {
                bindHost: form.bindHost, bindPort: form.bindPort,
                publicBase: form.publicBase.trim(), behindProxy: form.behindProxy,
                trustedProxies: form.trusted.split(",")
                    .map(function (s) { return s.trim() })
                    .filter(function (s) { return s !== "" })
            },
            tls: { enabled: form.tlsEnabled, mode: form.tlsMode,
                   certFile: form.certFile, keyFile: form.keyFile },
            relay: { udpEnabled: form.udpEnabled, udpPort: form.udpPort,
                     tcpEnabled: form.tcpEnabled, tcpPort: form.tcpPort }
        })
        form.dirty = false
        if (restart) Backend.act("restart")
    }

    Column {
        x: 28; y: 20
        width: root.width - 56
        spacing: 14

        Arc.ArcPageHeader {
            th: root.th
            title: "网络与域名"
            subtitle: "监听地址是本机绑哪个网卡；对外地址是别人访问你时用的那个"
        }

        Arc.ArcCard {
            width: parent.width
            th: root.th
            title: "绑定与对外"
            description: "反代 / 隧道 / 内网穿透下这两个值必然不同，混在一起是「装完连不上」的最常见原因。"
            Column {
                width: parent.width; spacing: 8
                Row {
                    width: parent.width; spacing: 10
                    Arc.ArcInput {
                        th: root.th; width: (parent.width - 10) / 2
                        label: "监听地址 bindHost"; text: form.bindHost
                        description: "0.0.0.0 = 所有网卡；只想本机用填 127.0.0.1"
                        onTextEdited: function (t) { form.bindHost = t; form.dirty = true }
                    }
                    Arc.ArcInput {
                        th: root.th; width: (parent.width - 10) / 2
                        label: "主端口 bindPort"; text: String(form.bindPort)
                        onTextEdited: function (t) { form.bindPort = parseInt(t) || 0; form.dirty = true }
                    }
                }
                Arc.ArcInput {
                    th: root.th; width: parent.width
                    label: "对外地址 publicBase"; placeholder: "https://cloud.school-a.edu.cn"
                    text: form.publicBase
                    description: "装机包靠它生成；留空则拒绝生成（fail-closed，刻意如此）"
                    onTextEdited: function (t) { form.publicBase = t; form.dirty = true }
                }
                Row {
                    width: parent.width; spacing: 10
                    Arc.ArcCheckbox {
                        th: root.th; width: (parent.width - 10) / 2
                        text: "前面有反向代理 / 隧道"
                        checkState: form.behindProxy ? 1 : 0
                        onToggled: function (v) { form.behindProxy = (v !== 0); form.dirty = true }
                    }
                    Arc.ArcInput {
                        th: root.th; width: (parent.width - 10) / 2
                        label: "信任的代理来源（逗号分隔）"; text: form.trusted
                        onTextEdited: function (t) { form.trusted = t; form.dirty = true }
                    }
                }
            }
        }

        Arc.ArcCard {
            width: parent.width
            th: root.th
            title: "TLS"
            description: "proxy = 证书由前面的反代终结；files = 用下面两个路径。"
            Column {
                width: parent.width; spacing: 8
                Row {
                    width: parent.width; spacing: 10
                    Arc.ArcCheckbox {
                        th: root.th; width: (parent.width - 10) / 2
                        text: "启用 TLS"
                        checkState: form.tlsEnabled ? 1 : 0
                        onToggled: function (v) { form.tlsEnabled = (v !== 0); form.dirty = true }
                    }
                    Arc.ArcSelect {
                        th: root.th; width: (parent.width - 10) / 2
                        label: "模式"
                        options: [ { value: "files", label: "files（自带证书）" },
                                   { value: "proxy", label: "proxy（反代终结）" } ]
                        value: form.tlsMode
                        onActivated: function (v) { form.tlsMode = v; form.dirty = true }
                    }
                }
                Row {
                    width: parent.width; spacing: 10
                    visible: form.tlsMode === "files"
                    Arc.ArcInput {
                        th: root.th; width: (parent.width - 10) / 2
                        label: "证书文件"; text: form.certFile
                        onTextEdited: function (t) { form.certFile = t; form.dirty = true }
                    }
                    Arc.ArcInput {
                        th: root.th; width: (parent.width - 10) / 2
                        label: "私钥文件"; text: form.keyFile
                        onTextEdited: function (t) { form.keyFile = t; form.dirty = true }
                    }
                }
            }
        }

        Pages.RelayCard { width: parent.width; th: root.th; form: form }

        Row {
            spacing: 10
            Arc.ArcButton {
                th: root.th; text: "保存"; variant: "primary"
                enabled: !Backend.busy
                onClicked: root.save(false)
            }
            Arc.ArcButton {
                th: root.th; text: "保存并重启云端"; variant: "secondary"
                enabled: !Backend.busy
                onClicked: root.save(true)
            }
        }
    }
}
