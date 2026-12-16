import QtQuick 2.15

// 灵动岛 · 收起态进度卡（2026-11-27）
//
// 只负责画：左侧环形进度 + 标题/字节数 + 底部线性进度条。
// 所有数据来自 bridge.morphData（C++ setOtaProgress / setFileTransfer 填好），
// 本文件不解析 JSON、不联网、不算业务。
//
// 为什么独立成文件：IslandMorph.qml 已在文件规模台账基线 344 行，白名单内
// 只许变短；把进度块搬出来既守住门禁，也让 OTA 与文件传输共用同一套视觉。
Item {
    id: card

    property var bridgeRef: null
    property var mdata: ({})
    property var th: null
    property string accent: "#4f9dff"
    property string track: "rgba(255,255,255,0.16)"

    readonly property bool ota: !!mdata.ota
    readonly property string phase: mdata.phase || "download"
    readonly property real bytes: Number(mdata.bytes) || 0
    readonly property real total: Number(mdata.total) || 0
    readonly property real fraction: total > 0 ? Math.max(0, Math.min(1, bytes / total)) : 0
    readonly property int percent: Math.round(fraction * 100)

    // 岛宽由 C++ 按 m_title 估算（200 出头），QML 字号比 C++ 度量字体大；
    // OTA 标题必须短，版本号才不会被 elide 成 "0..."。
    readonly property string titleText: ota
        ? ((phase === "installing" ? "安装 " : "更新 ") + (mdata.version || ""))
        : ("正在接收 " + (mdata.name || "文件"))
    readonly property string subText: {
        if (ota && phase === "installing")
            return "正在安装，完成后会自动重启"
        var base = percent + "% / " + mb(bytes) + "/" + mb(total) + " MB"
        if (!ota && (mdata.speedKbps || 0) > 0)
            base += " / " + mdata.speedKbps + " KB/s"
        return base
    }

    function mb(v) {
        v = Number(v) || 0
        return v > 0 ? Math.round(v / 1048576) : 0
    }

    // 左侧环形进度：与旧版位置一致（x=29, r=13），收起态 56px 高度内可读。
    Canvas {
        id: ring
        anchors.fill: parent
        onPaint: {
            var ctx = getContext("2d")
            ctx.clearRect(0, 0, width, height)
            var cx = 30, cy = height / 2, r = 13
            ctx.lineWidth = 3
            ctx.strokeStyle = card.track
            ctx.beginPath(); ctx.arc(cx, cy, r, 0, Math.PI * 2); ctx.stroke()
            ctx.strokeStyle = card.accent
            ctx.beginPath()
            ctx.arc(cx, cy, r, -Math.PI / 2, -Math.PI / 2 + card.fraction * Math.PI * 2)
            ctx.stroke()
        }
        Connections {
            target: card.bridgeRef
            function onChanged() { ring.requestPaint() }
        }
        Component.onCompleted: ring.requestPaint()
    }

    Text {
        id: title
        anchors.left: parent.left
        anchors.leftMargin: 56
        anchors.right: parent.right
        anchors.rightMargin: 16
        anchors.top: parent.top
        anchors.topMargin: 8
        text: card.titleText
        color: card.th ? card.th.fg : "#ffffff"
        font.family: "Microsoft YaHei UI"
        font.pixelSize: card.th ? card.th.fsTitle : 13
        font.weight: Font.Bold
        elide: Text.ElideRight
    }

    Text {
        id: sub
        anchors.left: title.left
        anchors.right: title.right
        anchors.top: title.bottom
        anchors.topMargin: 4
        text: card.subText
        color: card.th ? card.th.sub : "#9aa7b8"
        font.family: "Microsoft YaHei UI"
        font.pixelSize: card.th ? card.th.fsBody - 2 : 11
        elide: Text.ElideRight
    }

    // 底部线性进度条：总能看到"走到哪了"，环形只做辅助。
    Rectangle {
        id: barTrack
        anchors.left: parent.left
        anchors.leftMargin: 56
        anchors.right: parent.right
        anchors.rightMargin: 16
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 8
        height: 4
        radius: 2
        color: card.track

        Rectangle {
            height: parent.height
            width: parent.width * card.fraction
            radius: parent.radius
            color: card.accent
            Behavior on width {
                NumberAnimation { duration: card.th ? card.th.durShort : 160 }
            }
        }
    }
}


