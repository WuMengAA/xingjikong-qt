// 令牌页：打码显示 + 手打确认词才能重新生成。
//
// 明文本质上不该进这个窗口（snapshot 只给打码值）：持有控制台令牌的人
// 本来就能重新生成四把、能停服务、能改所有配置 —— 给他看明文不增加权限，
// 但「投屏时漏出去」是实打实的风险。所以这里刻意不提供"显示明文"按钮。
import QtQuick 2.15
import "../arc" as Arc

Item {
    id: root
    property var th: null
    signal navigate(string key)

    property string confirmWord: ""
    readonly property var meta: [
        { key: "deviceToken",  label: "设备令牌", where: "教室端 agent.env 的 STE_QT_WS_TOKEN" },
        { key: "adminToken",   label: "管理端令牌", where: "管理端桌面程序" },
        { key: "ticketSecret", label: "票据密钥", where: "站点 .env 与云端必须完全一致；也用作备份加密口令" },
        { key: "consoleToken", label: "控制台令牌", where: "本控制台 / 网页控制台登录用" }
    ]

    // snapshot 的 tokens 是 { key: {masked, length} }
    readonly property var rows: {
        var out = []
        for (var i = 0; i < root.meta.length; i++) {
            var m = root.meta[i]
            var t = (Backend.tokens && Backend.tokens[m.key]) || {}
            var len = t.length || 0
            out.push({
                key: m.key, label: m.label, where: m.where,
                masked: t.masked || "", length: len,
                state: len >= 16 ? "已配置" : (len > 0 ? "过弱" : "未生成")
            })
        }
        return out
    }

    Column {
        x: 28; y: 20
        width: root.width - 56
        spacing: 14

        Arc.ArcPageHeader {
            th: root.th
            title: "令牌"
            subtitle: "四把用途不同、互不复用；界面只显示打码值"
        }

        Arc.ArcCard {
            width: parent.width
            th: root.th
            title: "当前令牌"
            description: "打码是为了「别在投屏时漏出去」，不是安全边界。要看明文用命令行 supercloud.py tokens。"

            Column {
                width: parent.width; spacing: 0
                Repeater {
                    model: root.rows
                    delegate: Rectangle {
                        required property var modelData
                        width: parent.width
                        height: 62
                        color: "transparent"
                        Rectangle {
                            anchors.bottom: parent.bottom
                            width: parent.width; height: 1
                            color: root.th.c("BorderSubtle")
                        }
                        Column {
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width
                            spacing: 2
                            Row {
                                spacing: 10
                                Text {
                                    renderType: Text.NativeRendering; font.family: "Microsoft YaHei"
                                    text: modelData.label
                                    color: root.th.c("Foreground")
                                    font.pixelSize: root.th.design("TypeBase")
                                }
                                Arc.ArcBadge {
                                    th: root.th; small: true
                                    text: modelData.state
                                    tone: modelData.state === "已配置" ? "success"
                                        : modelData.state === "过弱" ? "warning" : "danger"
                                }
                                Text {
                                    renderType: Text.NativeRendering; font.family: "Consolas"
                                    visible: modelData.masked !== ""
                                    text: modelData.masked
                                    color: root.th.c("TextMuted")
                                    font.pixelSize: root.th.design("TypeSM")
                                }
                            }
                            Text {
                                renderType: Text.NativeRendering; font.family: "Microsoft YaHei"
                                width: parent.width; wrapMode: Text.Wrap
                                text: modelData.where
                                color: root.th.c("TextSecondary")
                                font.pixelSize: root.th.design("TypeSM")
                            }
                        }
                    }
                }
            }
        }

        Arc.ArcCard {
            width: parent.width
            th: root.th
            title: "重新生成四把"
            description: "后果：所有教室机都要重新下发装机包。设备令牌一换，现役设备连不上，直到新 agent.env 送到每一台。"

            Arc.ArcInput {
                th: root.th; width: parent.width
                label: "要重新生成，请手打「重新生成」四个字"; text: root.confirmWord
                placeholder: "重新生成"
                onTextEdited: function (t) { root.confirmWord = t }
            }
            Arc.ArcButton {
                th: root.th; text: "重新生成"; variant: "danger"
                enabled: !Backend.busy && root.confirmWord.trim() === "重新生成"
                onClicked: { Backend.regenTokens(); root.confirmWord = "" }
            }
            Text {
                renderType: Text.NativeRendering; font.family: "Microsoft YaHei"
                width: parent.width; wrapMode: Text.Wrap
                text: "不做「确定 / 取消」软确认：一个会被手快点掉的弹窗挡不住这件事。"
                color: root.th.c("TextMuted")
                font.pixelSize: root.th.design("TypeSM")
            }
        }

        Arc.ArcCard {
            width: parent.width
            th: root.th
            title: "边界"
            Column {
                width: parent.width; spacing: 4
                Text {
                    renderType: Text.NativeRendering; font.family: "Microsoft YaHei"
                    width: parent.width; wrapMode: Text.Wrap
                    text: "· ticketSecret 身兼票据签名与备份加密口令，换密钥后旧备份解不开。"
                    color: root.th.c("TextSecondary")
                    font.pixelSize: root.th.design("TypeSM")
                }
                Text {
                    renderType: Text.NativeRendering; font.family: "Microsoft YaHei"
                    width: parent.width; wrapMode: Text.Wrap
                    text: "· 重新生成会写 config/cloud.env 与 supercloud.json，但不会自动重启云端 —— 需要到总览页点「重启云端」。"
                    color: root.th.c("TextSecondary")
                    font.pixelSize: root.th.design("TypeSM")
                }
            }
        }
    }
}
