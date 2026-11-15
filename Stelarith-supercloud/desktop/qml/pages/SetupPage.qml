// 初始化页：五步清单 + 首次填写。
// 关键：每一步的「已完成」由 snapshot 里的证据给出，本页不自己判断，
// 也不提供「我配好了」这种打勾按钮 —— 打了勾不等于真的配好了。
import QtQuick 2.15
import "../arc" as Arc
import "." as Pages

Item {
    id: root
    property var th: null
    signal navigate(string key)

    readonly property var steps: Backend.setup.steps || []
    readonly property var notes: Backend.setup.notes || []

    // 表单：从快照回填，改完走 CLI 一次性落盘
    property string fSite: ""
    property string fSchool: ""
    property string fBase: ""
    property string fBindHost: ""
    property int fBindPort: 0
    property int fConsolePort: 0
    property bool dirty: false

    Component.onCompleted: fill()
    onStepsChanged: { if (!dirty) fill() }

    function fill() {
        fSite = Backend.site.name || ""
        fSchool = Backend.site.schoolName || ""
        fBase = Backend.network.publicBase || ""
        fBindHost = Backend.network.bindHost || ""
        fBindPort = Backend.network.bindPort || 0
        fConsolePort = Backend.consoleCfg.port || 0
    }

    // 走 act 通道？不行，act 只认固定动作。这里用 Backend.applySetup(...) 专用槽。
    function save() {
        Backend.applySetup(fSite, fSchool, fBase, fBindHost, fBindPort, fConsolePort)
        dirty = false
    }

    Column {
        x: 28; y: 20
        width: root.width - 56
        spacing: 14

        Arc.ArcPageHeader {
            th: root.th
            title: "初始化路径"
            subtitle: "完成 " + (Backend.setup.done || 0) + " / " + (Backend.setup.total || 5) +
                      " 步 · 每一步的「已完成」都是算出来的"
        }

        Arc.ArcProgress {
            th: root.th
            width: parent.width
            percentage: (Backend.setup.total || 5) > 0
                ? Math.round(100 * (Backend.setup.done || 0) / (Backend.setup.total || 5)) : 0
        }

        // 五步清单
        Column {
            width: parent.width
            spacing: 0
            Repeater {
                model: root.steps
                delegate: Rectangle {
                    required property var modelData
                    required property int index
                    width: parent.width
                    height: _row.implicitHeight + 20
                    color: "transparent"
                    Rectangle {
                        anchors.bottom: parent.bottom
                        width: parent.width; height: 1
                        color: root.th.c("BorderSubtle")
                    }
                    Row {
                        id: _row
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width
                        spacing: 12
                        Rectangle {
                            width: 22; height: 22; radius: 11
                            anchors.verticalCenter: parent.verticalCenter
                            color: modelData.done ? root.th.c("Success") : root.th.c("SurfaceMuted")
                            Text {
                                anchors.centerIn: parent
                                text: modelData.done ? "✓" : (index + 1)
                                color: modelData.done ? root.th.c("Background") : root.th.c("TextMuted")
                                font.pixelSize: 11
                                font.family: "Microsoft YaHei"
                            }
                        }
                        Column {
                            width: parent.width - 40
                            spacing: 2
                            Text {
                                renderType: Text.NativeRendering; font.family: "Microsoft YaHei"
                                text: modelData.title
                                color: root.th.c("Foreground")
                                font.pixelSize: root.th.design("TypeBase")
                            }
                            Text {
                                renderType: Text.NativeRendering; font.family: "Microsoft YaHei"
                                width: parent.width
                                wrapMode: Text.Wrap
                                text: modelData.evidence
                                color: root.th.c("TextSecondary")
                                font.pixelSize: root.th.design("TypeSM")
                            }
                            Text {
                                renderType: Text.NativeRendering; font.family: "Microsoft YaHei"
                                width: parent.width
                                wrapMode: Text.Wrap
                                visible: !modelData.done && modelData.fix !== ""
                                text: "怎么过：" + modelData.fix
                                color: root.th.c("Warning")
                                font.pixelSize: root.th.design("TypeSM")
                            }
                        }
                    }
                }
            }
        }

        // 首次填写
        Arc.ArcCard {
            width: parent.width
            th: root.th
            title: "首次填写"

            Column {
                width: parent.width
                spacing: 8
                Arc.ArcInput {
                    th: root.th; width: parent.width
                    label: "站点名称"; text: root.fSite
                    onTextEdited: function (t) { root.fSite = t; root.dirty = true }
                }
                Arc.ArcInput {
                    th: root.th; width: parent.width
                    label: "学校名称（可留空）"; text: root.fSchool
                    onTextEdited: function (t) { root.fSchool = t; root.dirty = true }
                }
                Arc.ArcInput {
                    th: root.th; width: parent.width
                    label: "对外地址"; placeholder: "https://cloud.school-a.edu.cn"
                    text: root.fBase
                    description: "只能填 协议://主机[:端口]，不要带路径和结尾斜杠。填成官方域名会被判为不通过。"
                    onTextEdited: function (t) { root.fBase = t; root.dirty = true }
                }
                Row {
                    width: parent.width
                    spacing: 10
                    Arc.ArcInput {
                        th: root.th; width: (parent.width - 20) / 3
                        label: "监听地址"; text: root.fBindHost
                        onTextEdited: function (t) { root.fBindHost = t; root.dirty = true }
                    }
                    Arc.ArcInput {
                        th: root.th; width: (parent.width - 20) / 3
                        label: "主端口"; text: String(root.fBindPort)
                        onTextEdited: function (t) { root.fBindPort = parseInt(t) || 0; root.dirty = true }
                    }
                    Arc.ArcInput {
                        th: root.th; width: (parent.width - 20) / 3
                        label: "控制台端口"; text: String(root.fConsolePort)
                        onTextEdited: function (t) { root.fConsolePort = parseInt(t) || 0; root.dirty = true }
                    }
                }
                Arc.ArcButton {
                    th: root.th; text: "保存首次配置"; variant: "primary"
                    enabled: !Backend.busy
                    onClicked: root.save()
                }
            }
        }

        Pages.SetupNotes { width: parent.width; th: root.th; notes: root.notes }
    }
}
