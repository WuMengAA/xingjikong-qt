import QtQuick 2.15
import "."

// 灵动岛 · 6 形态渲染层（2026-10-27 收口蓝图）
//
// 正交叠加在 faceModel 的 6 功能切面之上：切面是导航、形态是状态表达。
// 本层只在 morphMode !== "none" 时接管收起态胶囊的内容（由父层 islandMorphOn 控制 visible）。
//
// ⚠️ 铁律（§10.9）：本文件**不解析 JSON、不联网、不算业务** —— 所有数据来自
//    bridge.morphData（C++ 算好的强类型字典），只画 + 把按钮点击转成 bridge.morphAction(cmd)。
//
// 形态：progress(进度环) / countdown(倒计时) / alert(拦截告警) / marquee(跑马灯)
//       / audio(声波) / dock(快捷坞) / notice(静态通知)
// 优先级（C++ recomputeMorph 单点裁决）：countdown > alert > notice > marquee > progress > audio

Item {
    id: morph

    // ⚠️ 同 IslandRoot：不能声明名为 bridge 的属性，会自指成 null。
    readonly property var bridgeRef: (typeof bridge !== "undefined" && bridge) ? bridge : null
    readonly property string mode: bridgeRef ? (bridgeRef.morphMode || "none") : "none"
    readonly property var   mdata: bridgeRef ? (bridgeRef.morphData || {}) : ({})
    readonly property bool  expanded: root._expanded
    // ⚠️ 2026-11-05「跑马灯与固定通知重叠」的通用解：展开态一旦有**更高优先级的
    //    内容层**占了同一块面（面面板 / 面板态），本层所有展开态子渲染器必须让位。
    //    IslandRoot 里早已是既有范式（facePanelOn 让位），只有 morph 这层当初漏了。
    //    2026-11-12：历史面板已按删净退役，overlaysOn 不再含那个死开关。
    readonly property bool  overlaysOn: root.facePanelOn || root._panelOn
    // 展开态子渲染器的统一门：展开 且 没有更高优先级的面层
    readonly property bool  ownSurface: expanded && !overlaysOn
    readonly property var   th: root.th
    // 强调色（不依赖主题是否暴露 accent，避免 strokeStyle 取 undefined）
    readonly property string accent: morph.th.light ? "#1a73e8" : "#4f9dff"
    readonly property string track: morph.th.light ? "rgba(0,0,0,0.12)" : "rgba(255,255,255,0.16)"
    property real _beat: 0           // 声波动画节拍（Timer 推进，供竖线高度绑定）

    function iconForMode(m) {
        if (m === "progress")   return "download"
        if (m === "countdown")  return "clock"
        if (m === "alert")      return "shield"
        if (m === "marquee")    return "megaphone"
        if (m === "audio")      return "mic"
        if (m === "dock")       return "zap"
        if (m === "notice")     return "bell"
        return "bell"
    }
    function formatMMSS(sec) {
        sec = Math.max(0, Math.floor(sec))
        var h = Math.floor(sec / 3600)
        var m = Math.floor((sec % 3600) / 60)
        var s = sec % 60
        var mm = (m < 10 ? "0" : "") + m
        var ss = (s < 10 ? "0" : "") + s
        return h > 0 ? (h + ":" + mm + ":" + ss) : (mm + ":" + ss)
    }
    function collapsedText() {
        switch (morph.mode) {
        case "progress":  return "接收中 " + Math.round((morph.mdata.bytes||0)/(morph.mdata.total||1)*100) + "%"
        case "countdown": return morph.formatMMSS(morph.mdata.remainSec||0)
        case "alert":     return morph.mdata.title || "已拦截应用"
        case "marquee": {
            // 真实长通知优先 bridgeRef.desc→title（recomputeMorph 不填 mdata）；mdata.text 为演示兜底。
            var md = (morph.bridgeRef && (morph.bridgeRef.desc || morph.bridgeRef.title)) || morph.mdata.text || ""
            return md
        }
        case "audio":     return "语音对讲中"
        case "dock":      return "快捷操作"
        case "notice": {
            // 真实通知优先 bridgeRef.title/desc（recomputeMorph 只设 mode 不填 mdata）；mdata 为演示兜底。
            var nt = (morph.bridgeRef && morph.bridgeRef.title) || morph.mdata.title || ""
            var nd = (morph.bridgeRef && morph.bridgeRef.desc)  || morph.mdata.desc  || ""
            if (nt === "" && nd === "") return "收到通知"
            return (nt ? nt : "") + (nd ? "：" + nd : "")
        }
        }
        return ""
    }

    // 弹性过渡：形态切换 / 展开收起都走 OutBack，呼应灵动岛「果冻感」。
    // 时长走令牌（2026-11-02 门禁收口）：原来写死 200，值等于 durMid，
    // 但写死就意味着以后调令牌它不跟，形态淡入会比全岛其它过渡慢半拍。
    Behavior on opacity {
        NumberAnimation { duration: morph.th ? morph.th.durMid : 200; easing.type: Easing.Bezier; easing.bezierCurve: morph.th ? morph.th.easeStandard : [0.22, 1, 0.36, 1, 1, 1] }
    }

    // 声波竖线动画节拍：仅在 audio 形态推进，驱动竖线高度重算
    Timer {
        interval: 80; running: morph.mode === "audio"; repeat: true
        onTriggered: morph._beat += 80
    }

    // ════════════════════════════════════════════════════════════
    // 共用：左侧图标（收起态）
    // ════════════════════════════════════════════════════════════
    SvgIcon {
        id: mIcon
        visible: !morph.expanded && morph.mode !== "progress" && morph.mode !== "audio"
        name: morph.iconForMode(morph.mode)
        tint: morph.th.fg
        px: 22
        anchors.left: parent.left
        anchors.leftMargin: 14
        anchors.verticalCenter: parent.verticalCenter
    }

    Text {
        id: mText
        // ⚠️ 2026-11-05 修「跑马灯与固定通知重叠」：这一行只给**没有专用收起态渲染器**的
        //    形态兜底。countdown(:180 Text) / marquee(MarqueeText) / dock(dock Row) 各有
        //    专属组件，再画这一行就是同一块区域叠两遍（收起态直接糊成双影）。
        //    progress/audio 由 mIcon.visible 已排除（它们不画左侧图标）。
        //    dock 的收起态没有专用渲染器（大图标坞只在展开态），保留这一行「快捷操作」。
        visible: !morph.expanded && mIcon.visible && morph.collapsedText() !== ""
                 && morph.mode !== "countdown"
                 && morph.mode !== "marquee"
        text: morph.collapsedText()
        color: morph.th.fg
        font.pixelSize: morph.th.fsTitle
        font.weight: Font.Bold
        elide: Text.ElideRight
        anchors.left: mIcon.right
        anchors.leftMargin: 12
        anchors.right: parent.right
        anchors.rightMargin: 42
        anchors.verticalCenter: parent.verticalCenter
    }

    // ════════════════════════════════════════════════════════════
    // 1) 进度环形态（文件下发 / OTA）
    //    收起态：图标绕环形进度；展开态：文件名 + 速度 + 暂停/取消
    // ════════════════════════════════════════════════════════════
    Canvas {
        id: ring
        // 收起态左侧进度环；展开态仅在无更高优先级面层时画（overlaysOn 时让位，
        // 否则环会压在历史列表/面板首行上 —— 与 2026-11-05 重叠同批修正）。
        visible: morph.mode === "progress" && !morph.overlaysOn
        anchors.fill: parent
        onPaint: {
            var ctx = getContext("2d")
            ctx.clearRect(0, 0, width, height)
            var cx = 14 + 15, cy = height / 2, r = 13
            var total = morph.mdata.total || 0
            var p = total > 0 ? Math.min(1, (morph.mdata.bytes||0) / total) : 0
            ctx.lineWidth = 3
            ctx.strokeStyle = morph.track
            ctx.beginPath(); ctx.arc(cx, cy, r, 0, Math.PI*2); ctx.stroke()
            ctx.strokeStyle = morph.accent
            ctx.beginPath(); ctx.arc(cx, cy, r, -Math.PI/2, -Math.PI/2 + p*Math.PI*2); ctx.stroke()
        }
        // 进度变化 / 展开态变化都要重绘
        Connections {
            target: morph.bridgeRef
            function onChanged() { ring.requestPaint() }
        }
        Component.onCompleted: ring.requestPaint()

        Text {
            visible: morph.ownSurface
            text: (morph.mdata.name || "文件") + "\n" +
                  Math.round((morph.mdata.bytes||0)/1048576) + " / " +
                  Math.round((morph.mdata.total||0)/1048576) + " MB  ·  " +
                  (morph.mdata.speedKbps||0) + " KB/s"
            color: morph.th.fg
            font.pixelSize: morph.th ? morph.th.fsBody : 13
            wrapMode: Text.WrapAnywhere
            anchors.left: parent.left
            anchors.leftMargin: 42
            anchors.top: parent.top
            anchors.topMargin: 14
            anchors.right: parent.right
            anchors.rightMargin: 14
        }
        Row {
            visible: morph.ownSurface
            spacing: 10
            anchors.left: parent.left
            anchors.leftMargin: 42
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 14
            ActionButton {
                theme: morph.th; light: morph.th.light; role: "primary"
                label: "暂停"; onClicked: morph.bridgeRef.morphAction("pause")
            }
            ActionButton {
                theme: morph.th; light: morph.th.light; role: "secondary"
                label: "取消"; onClicked: morph.bridgeRef.morphAction("cancel")
            }
        }
    }

    // ════════════════════════════════════════════════════════════
    // 2) 倒计时 / 沙漏形态（考试 / 定时锁屏）
    //    收起态：沙漏图标 + MM:SS；展开态：提示文案
    // ════════════════════════════════════════════════════════════
    Text {
        visible: morph.mode === "countdown" && !morph.expanded
        text: morph.formatMMSS(morph.mdata.remainSec||0)
        color: morph.th.fg
        font.pixelSize: morph.th ? morph.th.fsTitleSm : 18
        font.weight: Font.Bold
        anchors.left: mIcon.right
        anchors.leftMargin: 12
        anchors.verticalCenter: parent.verticalCenter
    }
    Column {
        visible: morph.mode === "countdown" && morph.ownSurface
        anchors.left: parent.left
        anchors.leftMargin: 42
        anchors.verticalCenter: parent.verticalCenter
        anchors.right: parent.right
        anchors.rightMargin: 14
        Text {
            text: morph.mdata.label || "倒计时"
            color: morph.th.fg
            font.pixelSize: morph.th ? morph.th.fsTitle : 15
            font.weight: Font.Bold
        }
        Text {
            text: morph.mdata.sub || ""
            color: morph.th.sub
            font.pixelSize: morph.th ? morph.th.fsBody : 13
            topPadding: 4
        }
    }

    // ════════════════════════════════════════════════════════════
    // 3) 拦截告警形态（仅被控端；3 秒后转灰暗）
    // ════════════════════════════════════════════════════════════
    Column {
        visible: morph.mode === "alert" && morph.ownSurface
        anchors.left: parent.left
        anchors.leftMargin: 42
        anchors.verticalCenter: parent.verticalCenter
        anchors.right: parent.right
        anchors.rightMargin: 14
        Text {
            text: morph.mdata.title || "已拦截应用"
            color: "#ff6b6b"
            font.pixelSize: morph.th ? morph.th.fsTitle : 15
            font.weight: Font.Bold
        }
        Text {
            text: (morph.mdata.apps ? morph.mdata.apps.join("、") : "") + "\n" + (morph.mdata.reason || "")
            color: morph.th.sub
            font.pixelSize: morph.th ? morph.th.fsBody : 13
            topPadding: 4
            wrapMode: Text.WrapAnywhere
        }
    }

    // ════════════════════════════════════════════════════════════
    // 4) 跑马灯形态（长文本 / 紧急广播）—— **只在收起态滚动**
    //    超长才滚（MarqueeText.running 判 implicitWidth > width），短的静止不动。
    //    ⚠️ 2026-11-05 修「跑马灯与固定通知重叠」：visible 补 `!expanded`，
    //    否则展开态这层仍盖在 expandedCol/历史面板之上（用户报的那张截图）。
    // ════════════════════════════════════════════════════════════
    MarqueeText {
        visible: morph.mode === "marquee" && !morph.expanded
        text: (morph.bridgeRef && (morph.bridgeRef.desc || morph.bridgeRef.title))
              ? (morph.bridgeRef.desc || morph.bridgeRef.title)
              : (morph.mdata.text || "")
        theme: morph.th
        px: morph.th.fsTitle
        bold: true
        speed: 50                    // 50px/s，防晃眼
        anchors.left: mIcon.right
        anchors.leftMargin: 12
        anchors.right: parent.right
        anchors.rightMargin: 42
        anchors.verticalCenter: parent.verticalCenter
    }
    // ⚠️ 2026-11-05 删「marquee 展开态浮层」（原 :254-283：整块 marqueeFull Text +
    //    「确认收到」按钮）。理由与 2026-10-31 删 notice 展开态表单**完全同源**：
    //    展开态下 expandedCol（主内容区）已用真实 _title/_desc 渲染同一条通知，
    //    这层再从 anchors.fill 位置整屏铺一遍，就是"跑马灯与固定通知重叠"的直接成因。
    //    删除不损失关闭路径：morphAction("confirm"/"dismiss") 仍可由主内容区触发。

    // ════════════════════════════════════════════════════════════
    // 5) 声波形态（语音对讲）—— 收起态 3 根跳动竖线
    // ════════════════════════════════════════════════════════════
    Row {
        id: audioBars
        visible: morph.mode === "audio" && !morph.expanded
        spacing: 4
        anchors.left: mIcon.right
        anchors.leftMargin: 12
        anchors.verticalCenter: parent.verticalCenter
        Repeater {
            model: 3
            Rectangle {
                width: 4
                radius: 2
                color: morph.accent
                // 有真实频谱（bridge.spectrumBands 前 3 带）就用它；否则用 _beat 动画兜底
                height: {
                    var b = morph.bridgeRef ? morph.bridgeRef.spectrumBands : []
                    var v = (b && b.length > index) ? b[index] : 0
                    if (!(v > 0)) v = Math.abs(Math.sin(morph._beat/200 + index)) * 0.8 + 0.2
                    return 8 + v * 18
                }
            }
        }
    }

    // ════════════════════════════════════════════════════════════
    // 6) 快捷操作坞形态（展开态横排 4 枚大图标按钮）
    // ════════════════════════════════════════════════════════════
    Row {
        // 快捷坞是**展开态**组件（4 枚 56×56 大图标横排）；收起态只有左侧图标，
        // 所以必须收 expanded 门。原实现无此判定，收起态会把这排大图标直接铺在
        // 680×38 的横条上（2026-11-05 与跑马灯重叠同批修正）。
        visible: morph.mode === "dock" && morph.ownSurface
        spacing: 18
        anchors.centerIn: parent
        Repeater {
            model: morph.mdata.actions || []
            Item {
                width: 56; height: 56
                SvgIcon {
                    name: modelData.icon || "zap"
                    tint: morph.th.fg
                    px: 28
                    anchors.centerIn: parent
                }
                MouseArea {
                    anchors.fill: parent
                    onClicked: morph.bridgeRef.morphAction(modelData.cmd || "")
                }
            }
        }
    }

    // ════════════════════════════════════════════════════════════
    // 7) 静态通知形态（notice）—— 收起态胶囊（图标 + 标题）
    // ════════════════════════════════════════════════════════════
    // ⚠️ 2026-10-31 修「展开态冒出'通知/知道了'」：本形态**只接管收起态**胶囊
    //    （mIcon + mText 已在上方按 !expanded 画）。原实现画了一个
    //    `morph.mode==="notice" && morph.expanded` 的展开态表单（标题+描述+
    //    「知道了」按钮）——但展开态下 expandedCol（主内容区）已经用真实
    //    _title/_desc 渲染了通知，且自动裁决时 morphData 根本未填（recomputeMorph
    //    只设 mode），表单退化成"通知/知道了"垃圾浮层，与主内容/历史面板重叠。
    //    展开态由主内容区独占，本形态不再重复渲染（收起态胶囊不受影响）。
    //    （原展开态表单已删除，2026-10-31。）
}
