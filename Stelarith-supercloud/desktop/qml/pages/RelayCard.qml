// 闪传中继卡。form 是父页面传进来的**同一个 QtObject 引用**（var 引用语义），
// 子组件直接改 form.xxx，父页面保存时读到的就是新值 —— 不需要双向绑定或信号回写。
//
// ★ 根必须是 Item 而不是 Arc.ArcCard：以 ArcCard 为根时，QML 把
//   `th: root.th` 的赋值当成「父组件声明」，th 会被解析成 null，
//   ArcCard 内部 th.c(...) 全部 TypeError（逐页自检抓到 13 条）。
import QtQuick 2.15
import "../arc" as Arc

Item {
    id: root
    property var th: null
    property var form: null
    implicitHeight: card.implicitHeight

    Arc.ArcCard {
        id: card
        width: root.width
        th: root.th
        title: "闪传中继"
        description: "中继端口与主服务分开，可以单独关。UDP 没有握手，本机探测不了通断。"

        Column {
            width: parent.width
            spacing: 8

            Row {
                width: parent.width; spacing: 10
                Arc.ArcCheckbox {
                    th: root.th; width: (parent.width - 10) / 2
                    text: "UDP 中继"
                    checkState: root.form.udpEnabled ? 1 : 0
                    onToggled: function (v) { root.form.udpEnabled = (v !== 0); root.form.dirty = true }
                }
                Arc.ArcInput {
                    th: root.th; width: (parent.width - 10) / 2
                    label: "UDP 端口"; text: String(root.form.udpPort)
                    onTextEdited: function (t) { root.form.udpPort = parseInt(t) || 0; root.form.dirty = true }
                }
            }

            Row {
                width: parent.width; spacing: 10
                Arc.ArcCheckbox {
                    th: root.th; width: (parent.width - 10) / 2
                    text: "TCP 中继"
                    checkState: root.form.tcpEnabled ? 1 : 0
                    onToggled: function (v) { root.form.tcpEnabled = (v !== 0); root.form.dirty = true }
                }
                Arc.ArcInput {
                    th: root.th; width: (parent.width - 10) / 2
                    label: "TCP 端口"; text: String(root.form.tcpPort)
                    onTextEdited: function (t) { root.form.tcpPort = parseInt(t) || 0; root.form.dirty = true }
                }
            }
        }
    }
}
