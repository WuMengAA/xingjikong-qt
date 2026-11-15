// 总览页：状态 + 健康探测 + 服务动作。
// 用 arc/ 的 Card / Badge / Progress / Button，不自己画颜色与字号。
import QtQuick 2.15
import "../arc" as Arc

Item {
    id: root
    property var th: null
    signal navigate(string key)

    readonly property var steps: Backend.setup.steps || []
    readonly property var probeChecks: Backend.probe.checks || []

    Column {
        x: 28; y: 24
        width: root.width - 56
        spacing: 16

        Arc.ArcPageHeader {
            th: root.th
            title: "总览"
            subtitle: (Backend.site.name || "") !== "" ? Backend.site.name : "超级云端 · 一体化运行包"
        }

        // 三张指标卡：用真读数，缺数据就写「—」，不编
        Row {
            width: parent.width
            spacing: 12

            Arc.ArcCard {
                width: (parent.width - 24) / 3
                th: root.th
                title: "云端服务"
                description: Backend.cloud.running
                    ? ("pid " + Backend.cloud.pid + " · 端口 " + Backend.cloud.bindPort)
                    : "未运行"
                Arc.ArcBadge {
                    th: root.th
                    text: Backend.cloud.running ? "运行中" : "已停止"
                    // 不用 "neutral"：QML 绑定会为依赖跟踪把三元两支都求值，
                    // neutral 支会去查 arc/ControlTokens.js 里并不存在的
                    // Badge.NeutralBackground / NeutralBorder，刷两条 console.warn。
                    // "warning" 的 Success/Warning/Danger 系列令牌齐全，语义也贴「已停止」。
                    tone: (Backend.cloud.running === true) ? "success" : "warning"
                }
            }

            Arc.ArcCard {
                width: (parent.width - 24) / 3
                th: root.th
                title: "初始化"
                description: "完成 " + (Backend.setup.done || 0) + " / " + (Backend.setup.total || 5) + " 步"
                Arc.ArcProgress {
                    th: root.th
                    width: parent.width - 40
                    percentage: (Backend.setup.total || 5) > 0
                        ? Math.round(100 * (Backend.setup.done || 0) / (Backend.setup.total || 5)) : 0
                }
            }

            Arc.ArcCard {
                width: (parent.width - 24) / 3
                th: root.th
                title: "接入设备"
                description: "已签发 " + (Backend.enrollSummary.total || 0) +
                             " 张 · 核销 " + (Backend.enrollSummary.devices || 0) + " 台"
            }
        }

        Arc.ArcCard {
            width: parent.width
            th: root.th
            title: "服务控制"

            Row {
                width: parent.width
                spacing: 10
                Arc.ArcButton {
                    th: root.th; text: "启动云端"; variant: "primary"
                    enabled: !Backend.busy && !((Backend.cloud.running === true))
                    onClicked: Backend.act("start")
                }
                Arc.ArcButton {
                    th: root.th; text: "重启云端"; variant: "secondary"
                    enabled: !Backend.busy && ((Backend.cloud.running === true))
                    onClicked: Backend.act("restart")
                }
                Arc.ArcButton {
                    th: root.th; text: "停止云端"; variant: "ghost"
                    enabled: !Backend.busy && (Backend.cloud.running === true)
                    onClicked: Backend.act("stop")
                }
                Arc.ArcButton {
                    th: root.th; text: "立即备份"; variant: "secondary"
                    enabled: !Backend.busy
                    onClicked: Backend.act("backup")
                }
            }
        }

        Arc.ArcCard {
            width: parent.width
            th: root.th
            title: "健康探测"
            description: Backend.cloud.running
                ? "进程活着不等于服务能用：这四项是真的打 HTTP。"
                : "云端未运行，没有探测结果。"

            Column {
                width: parent.width
                spacing: 6
                Repeater {
                    model: root.probeChecks
                    delegate: Row {
                        required property var modelData
                        width: parent.width
                        spacing: 10
                        Arc.ArcBadge {
                            th: root.th
                            text: modelData.ok ? "通过" : "未过"
                            tone: modelData.ok ? "success" : "danger"
                            small: true
                        }
                        Text {
                            renderType: Text.NativeRendering; font.family: "Microsoft YaHei"
                            width: 110
                            anchors.verticalCenter: parent.verticalCenter
                            text: modelData.name
                            color: root.th.c("Foreground")
                            font.pixelSize: root.th.design("TypeSM")
                        }
                        Text {
                            renderType: Text.NativeRendering; font.family: "Microsoft YaHei"
                            width: parent.width - 200
                            anchors.verticalCenter: parent.verticalCenter
                            text: modelData.detail
                            color: root.th.c("TextSecondary")
                            font.pixelSize: root.th.design("TypeSM")
                            elide: Text.ElideRight
                        }
                    }
                }
            }
        }

        Arc.ArcCard {
            width: parent.width
            th: root.th
            title: "网络"
            description: "对外地址 " + (Backend.network.publicBase !== "" ? Backend.network.publicBase : "（未配置）")

            Column {
                width: parent.width
                spacing: 4
                Text {
                    renderType: Text.NativeRendering; font.family: "Microsoft YaHei"
                    text: "监听 " + Backend.network.bindHost + ":" + Backend.network.bindPort
                    color: root.th.c("TextSecondary")
                    font.pixelSize: root.th.design("TypeSM")
                }
                Text {
                    renderType: Text.NativeRendering; font.family: "Microsoft YaHei"
                    text: "设备接入 " + (Backend.network.agentWsUrl !== "" ? Backend.network.agentWsUrl : "（未生成）")
                    color: root.th.c("TextSecondary")
                    font.pixelSize: root.th.design("TypeSM")
                }
            }
        }
    }
}
