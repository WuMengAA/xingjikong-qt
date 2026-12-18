import QtQuick 2.15
import "."

// 状态栏 · 抽奖通知卡（2026-12-04 · 0.7.0 §2.3）
//
// ── 它是什么 ────────────────────────────────────────────────────
//  抽奖在设备端**不是一个页面**，而是岛的一块面：活动名、奖品、开奖倒计时、
//  本机参与状态、开奖结果，全在这一张卡上说清。点「参与」只发一条指令，
//  校验全在服务端（唯一键防重复、范围/时间由云端判）。
//
// ── 数据从哪来 ──────────────────────────────────────────────────
//  info 由 PanelDomain::build("lottery") 组装（LotteryState 缓存 WS 推送），
//  本文件只做展示映射：不解析 JSON、不连网、不算业务规则。
//
// ── 文案边界 ────────────────────────────────────────────────────
//  不写"必中/保底/一定有奖"，统一以 info.note 收尾（以管理端公布为准）。
Item {
    id: card

    property var th: null
    property var info: ({})
    property var bridgeRef: null

    readonly property string status: card.info.status || ""
    readonly property bool joined: card.info.joined === true
    readonly property double drawAt: Number(card.info.drawAt || 0)

    // 倒计时每秒刷新；只有"进行中"才需要跳秒，其他状态停下省电。
    property int tick: 0
    Timer {
        interval: 1000
        repeat: true
        running: card.status === "scheduled"
        onTriggered: card.tick++
    }

    readonly property double leftSec: {
        card.tick                                   // ← 绑定依赖
        return card.drawAt > 0 ? Math.max(0, (card.drawAt - Date.now()) / 1000) : 0
    }
    function two(n) { return (n < 10 ? "0" : "") + n }
    readonly property string countdownText: {
        if (card.drawAt <= 0) return "待定"
        const s = Math.floor(card.leftSec)
        const d = Math.floor(s / 86400)
        const h = Math.floor((s % 86400) / 3600)
        const m = Math.floor((s % 3600) / 60)
        const sec = s % 60
        if (d > 0) return d + " 天 " + two(h) + ":" + two(m)
        return two(h) + ":" + two(m) + ":" + two(sec)
    }

    // 状态一律由 C++ 的 status 决定，QML 不自己推断"是否到点"。
    readonly property string stateText: {
        if (card.status === "scheduled")
            return card.joined ? (card.leftSec <= 0 ? "即将开奖" : "已参与") : "可参与"
        if (card.status === "drawn") return "已开奖"
        if (card.status === "cancelled") return "已取消"
        return ""
    }

    readonly property color fg: card.th ? card.th.fg : "#FAFAFA"
    readonly property color sub: card.th ? card.th.sub : "#9AA7B8"
    readonly property color accent: card.th ? card.th.accent : "#4F9DFF"
    readonly property color soft: Qt.rgba(accent.r, accent.g, accent.b,
                                          card.th && card.th.light ? 0.10 : 0.16)

    Column {
        anchors.centerIn: parent
        width: Math.min(parent.width - 40, 520)
        spacing: 8

        // 标题 + 状态标签
        Item {
            width: parent.width
            height: titleText.implicitHeight

            Text {
                id: titleText
                width: parent.width - stateChip.width - 10
                text: card.info.title || "抽奖活动"
                color: card.fg
                font.family: "Microsoft YaHei UI"
                font.pixelSize: card.th ? card.th.fsTitle + 3 : 18
                font.weight: Font.Bold
                elide: Text.ElideRight
            }

            Rectangle {
                id: stateChip
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                width: stateLabel.implicitWidth + 14
                height: 20
                radius: 10
                color: card.soft

                Text {
                    id: stateLabel
                    anchors.centerIn: parent
                    text: card.stateText
                    color: card.accent
                    font.family: "Microsoft YaHei UI"
                    font.pixelSize: card.th ? card.th.fsNote : 12
                    font.weight: Font.DemiBold
                }
            }
        }

        // 倒计时（进行中才有意义）
        Text {
            width: parent.width
            visible: card.status === "scheduled" && card.drawAt > 0
            text: "距开奖  " + card.countdownText
            color: card.leftSec <= 60 ? card.accent : card.sub
            font.family: "Microsoft YaHei UI"
            font.pixelSize: card.th ? card.th.fsBodyLg + 2 : 17
            font.weight: Font.Medium
        }

        // 奖品与规则摘要（C++ 已拼好，不在这里拼字符串）
        Text {
            width: parent.width
            text: card.info.summary || ""
            color: card.sub
            font.family: "Microsoft YaHei UI"
            font.pixelSize: card.th ? card.th.fsNote + 1 : 13
            wrapMode: Text.WordWrap
            maximumLineCount: 3
            elide: Text.ElideRight
        }

        // 参与按钮：只在可参与时出现；已参与/已开奖只读
        ActionButton {
            visible: card.status === "scheduled" && !card.joined
            theme: card.th
            label: "参与"
            role: "primary"
            onClicked: if (card.bridgeRef) card.bridgeRef.lotteryParticipate()
        }

        Text {
            width: parent.width
            text: card.info.note || ""
            color: card.sub
            opacity: 0.75
            font.family: "Microsoft YaHei UI"
            font.pixelSize: card.th ? card.th.fsNote - 1 : 11
        }
    }
}
