import QtQuick 2.15
import "."
// 灵动岛 · 通知入场动效层（2026-11-17 立 · 2026-12-04 重做第二版）
//
// 用户口径：不同效果不同动效、长度不断放大、要发光/泛光/描边、幅度递增。
// 第二版把「整面染色」让位给「一根线长出来 + 边光外扩」，wash 只留 0.02~0.12 的底：
//   · remind 一根细线向两侧生长 + 一圈边光轻推（弱 ~400ms）
//   · inform 两道线先后生长（第二道更粗更亮）+ 两波环逐次推远推粗（中 ~600ms）
//   · urgent 三次快闪 + 三段线依次长出 + 三波冲击环逐次加强（强 ~520ms）
// 纪律：播哪种语言由 C++ 的 fxKind 单点裁决，本文件只读照播；strength 只由 kind 映射，
//   位移/粗细/透明度都乘它 ——「越严重越张扬」是同一条曲线上的加法（§9.2、§9.5）。
// clip:false：泛光要溢出到卡边之外，裁剪会把外圈光切掉。
Item {
    id: fx
    objectName: "islandNotifyFx"
    property var th: null
    property string severity: ""
    property string kind: "none"
    // 令牌阶梯：从 th 取，viewer/离屏无 th 时回落等值（不是"更好看"的第二套值）
    readonly property int dInstant: fx.th ? fx.th.durInstant : 90
    readonly property int dXShort:  fx.th ? fx.th.durXShort  : 120
    readonly property int dShort:   fx.th ? fx.th.durShort   : 160
    readonly property int dMid:     fx.th ? fx.th.durMid     : 200
    readonly property int dLong:    fx.th ? fx.th.durLong    : 380
    readonly property int dXLong:   fx.th ? fx.th.durXLong   : 600
    readonly property var easeStandard: fx.th ? fx.th.easeStandard : [0.22, 1, 0.36, 1, 1, 1]
    readonly property var easeEnter:    fx.th ? fx.th.easeEnter    : [0.16, 1, 0.30, 1, 1, 1]
    clip: false
    visible: false
    enabled: false   // 只画不接事件：动效播放期间岛上的按钮照常可点
    readonly property color fxColor: {
        if (fx.severity === "urgent") return fx.th ? fx.th.severityColor("urgent") : "#B3261E"
        // 真实 severity 四档是 notice/remind/warning/urgent；inform 只作预览兼容
        if (fx.severity === "warning" || fx.severity === "inform") return fx.th ? fx.th.severityColor("warning") : "#C88C0A"
        return fx.th ? fx.th.severityColor("remind") : "#148C3C"
    }
    // 强度：曲线在 IslandTheme.notifyStrength（单一真源）；无主题时才走回退式
    readonly property real strength: fx.th ? fx.th.notifyStrength(fx.kind) : (fx.kind === "flash" ? 1.0 : (fx.kind === "breathe" ? 0.75 : 0.45))
    // 极淡底色：只负责"这张卡亮了一下"，主体效果交给线/边光
    Rectangle { id: wash; objectName: "notifyFxWash"; anchors.fill: parent; color: fx.fxColor; opacity: 0 }
    Rectangle {   // 主视觉：一根线在长出来（x 跟随 width 居中 = 长度放大）
        id: beam
        objectName: "notifyFxBeam"
        x: (fx.width - width) / 2
        width: 0
        height: 3 + fx.strength * 4
        y: fx.height * 0.5
        radius: height / 2
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0.0; color: "transparent" }
            GradientStop { position: 0.5; color: fx.fxColor }
            GradientStop { position: 1.0; color: "transparent" }
        }
        opacity: 0
    }
    // 泛光 + 描边层（卡内柔光 + 中圈实边 + 外圈粗泛光）
    IslandNotifyHalo {
        id: halo
        anchors.fill: parent
        th: fx.th; color: fx.fxColor
        radius: fx.th ? fx.th.rCard : 10
        strength: fx.strength
    }
    // C++ 单点裁决动效种类（fxKind）：QML 只读照播，不再拿 severity 自己解释（§10.9）。
    function play(kind, sev) {
        const k = (kind === "slide" || kind === "breathe" || kind === "flash")
                  ? kind : (sev === "urgent" ? "flash" : sev === "inform" ? "breathe" : "slide");
        if (k === "none") return
        aRemind.stop(); aInform.stop(); aUrgent.stop()
        fx.reset()
        fx.severity = sev
        fx.kind = k
        fx.visible = true
        if (k === "slide") aRemind.start()
        else if (k === "breathe") aInform.start()
        else aUrgent.start()
    }

    function reset() {
        wash.opacity = 0
        beam.opacity = 0
        beam.width = 0
        beam.height = 3 + fx.strength * 4
        beam.y = fx.height * 0.18
        halo.reset()
    }

    function finish() { fx.reset(); fx.visible = false }
    // ── remind：一根细线从中线向两侧生长 + 一圈边光轻推（弱） ─────────────
    SequentialAnimation {
        id: aRemind
        ParallelAnimation {
            NumberAnimation { target: beam; property: "width"; from: 0; to: fx.width; duration: fx.dLong; easing.type: Easing.Bezier; easing.bezierCurve: fx.easeEnter }
            NumberAnimation { target: beam; property: "opacity"; from: 0; to: 0.95; duration: fx.dShort }
            NumberAnimation { target: beam; property: "y"; from: fx.height * 0.18; to: fx.height * 0.26; duration: fx.dLong }
            NumberAnimation { target: wash; property: "opacity"; from: 0; to: 0.02; duration: fx.dMid }
            NumberAnimation { target: halo; property: "ringInset"; from: 0; to: 12; duration: fx.dLong; easing.type: Easing.Bezier; easing.bezierCurve: fx.easeStandard }
            NumberAnimation { target: halo; property: "ringWidth"; from: 1; to: 4; duration: fx.dLong }
            NumberAnimation { target: halo; property: "ringOpacity"; from: 0.75; to: 0; duration: fx.dLong }
            NumberAnimation { target: halo; property: "glowSpread"; from: 0; to: 7; duration: fx.dLong }
            NumberAnimation { target: halo; property: "glowOpacity"; from: 0; to: 0.55; duration: fx.dShort }
        }
        ParallelAnimation {
            NumberAnimation { target: beam; property: "opacity"; to: 0; duration: fx.dShort }
            NumberAnimation { target: wash; property: "opacity"; to: 0; duration: fx.dMid }
            NumberAnimation { target: halo; property: "glowOpacity"; to: 0; duration: fx.dMid }
            NumberAnimation { target: halo; property: "glowSpread"; to: 12; duration: fx.dMid }
        }
        ScriptAction { script: fx.finish() }
    }
    // ── inform：两道线先后生长（第二道更粗更亮）+ 两波圆环逐次推远推粗（中） ──
    SequentialAnimation {
        id: aInform
        ParallelAnimation {   // 波 1：上三分之一处
            NumberAnimation { target: beam; property: "y"; to: fx.height * 0.18; duration: 1 }
            NumberAnimation { target: beam; property: "width"; from: 0; to: fx.width; duration: fx.dXShort * 1.6; easing.type: Easing.Bezier; easing.bezierCurve: fx.easeEnter }
            NumberAnimation { target: beam; property: "opacity"; from: 0; to: 0.8; duration: fx.dXShort }
            NumberAnimation { target: halo; property: "ringInset"; from: 0; to: 14; duration: fx.dMid * 1.6; easing.type: Easing.Bezier; easing.bezierCurve: fx.easeStandard }
            NumberAnimation { target: halo; property: "ringWidth"; from: 1.5; to: 7; duration: fx.dMid * 1.6 }
            NumberAnimation { target: halo; property: "ringOpacity"; from: 0.7; to: 0; duration: fx.dMid * 1.6 }
            NumberAnimation { target: halo; property: "glowSpread"; from: 0; to: 8; duration: fx.dMid * 1.6 }
            NumberAnimation { target: halo; property: "glowOpacity"; from: 0; to: 0.7; duration: fx.dXShort }
            NumberAnimation { target: wash; property: "opacity"; from: 0; to: 0.03; duration: fx.dMid }
        }
        ParallelAnimation {   // 波 2：下三分之一处，更粗更亮更长（幅度递增）
            NumberAnimation { target: beam; property: "y"; to: fx.height * 0.82; duration: fx.dShort }
            NumberAnimation { target: beam; property: "height"; to: 6 + fx.strength * 4; duration: fx.dShort }
            NumberAnimation { target: beam; property: "width"; from: 0; to: fx.width; duration: fx.dMid * 1.5; easing.type: Easing.Bezier; easing.bezierCurve: fx.easeEnter }
            NumberAnimation { target: beam; property: "opacity"; from: 0; to: 1.0; duration: fx.dShort }
            NumberAnimation { target: halo; property: "ringInset"; from: 0; to: 26; duration: fx.dXLong * 0.75; easing.type: Easing.Bezier; easing.bezierCurve: fx.easeStandard }
            NumberAnimation { target: halo; property: "ringWidth"; from: 2.5; to: 13; duration: fx.dXLong * 0.75 }
            NumberAnimation { target: halo; property: "ringOpacity"; from: 0.85; to: 0; duration: fx.dXLong * 0.75 }
            NumberAnimation { target: halo; property: "glowSpread"; from: 8; to: 18; duration: fx.dXLong * 0.75 }
            NumberAnimation { target: halo; property: "glowOpacity"; from: 0.7; to: 0.95; duration: fx.dShort }
            NumberAnimation { target: wash; property: "opacity"; from: 0.02; to: 0.05; duration: fx.dMid }
        }
        ParallelAnimation {
            NumberAnimation { target: beam; property: "opacity"; to: 0; duration: fx.dShort }
            NumberAnimation { target: wash; property: "opacity"; to: 0; duration: fx.dMid }
            NumberAnimation { target: halo; property: "glowOpacity"; to: 0; duration: fx.dMid }
        }
        ScriptAction { script: fx.finish() }
    }
    // ── urgent：三次快闪 + 三段线依次长出 + 三波冲击环逐次加强（强） ──────
    SequentialAnimation {
        id: aUrgent
        ParallelAnimation {
            SequentialAnimation {
                loops: 3
                NumberAnimation { target: wash; property: "opacity"; from: 0; to: 0.12; duration: fx.dInstant }
                NumberAnimation { target: wash; property: "opacity"; to: 0.02; duration: fx.dInstant }
            }
            // 三段线：位置依次下移、越往后越粗
            SequentialAnimation {
                ParallelAnimation {
                    NumberAnimation { target: beam; property: "y"; to: fx.height * 0.18; duration: 1 }
                    NumberAnimation { target: beam; property: "width"; from: 0; to: fx.width; duration: fx.dXShort; easing.type: Easing.Bezier; easing.bezierCurve: fx.easeEnter }
                    NumberAnimation { target: beam; property: "opacity"; from: 0; to: 0.9; duration: 1 }
                }
                ParallelAnimation {
                    NumberAnimation { target: beam; property: "y"; to: fx.height * 0.50; duration: fx.dInstant }
                    NumberAnimation { target: beam; property: "width"; from: 0; to: fx.width; duration: fx.dXShort; easing.type: Easing.Bezier; easing.bezierCurve: fx.easeEnter }
                    NumberAnimation { target: beam; property: "height"; to: 7 + fx.strength * 4; duration: 1 }
                }
                ParallelAnimation {
                    NumberAnimation { target: beam; property: "y"; to: fx.height * 0.82; duration: fx.dInstant }
                    NumberAnimation { target: beam; property: "width"; from: 0; to: fx.width; duration: fx.dXShort * 1.3; easing.type: Easing.Bezier; easing.bezierCurve: fx.easeEnter }
                    NumberAnimation { target: beam; property: "height"; to: 9 + fx.strength * 5; duration: 1 }
                    NumberAnimation { target: beam; property: "opacity"; to: 1.0; duration: 1 }
                }
            }
            // 冲击环三波：起点 22/32/44，粗细 4/9/15 —— 逐次加强
            SequentialAnimation {
                ParallelAnimation {
                    NumberAnimation { target: halo; property: "ringInset"; from: 0; to: 12; duration: fx.dMid; easing.type: Easing.Bezier; easing.bezierCurve: fx.easeStandard }
                    NumberAnimation { target: halo; property: "ringWidth"; from: 2; to: 4; duration: fx.dMid }
                    NumberAnimation { target: halo; property: "ringOpacity"; from: 0.8; to: 0; duration: fx.dMid }
                }
                ParallelAnimation {
                    NumberAnimation { target: halo; property: "ringInset"; from: 0; to: 22; duration: fx.dMid; easing.type: Easing.Bezier; easing.bezierCurve: fx.easeStandard }
                    NumberAnimation { target: halo; property: "ringWidth"; from: 3; to: 9; duration: fx.dMid }
                    NumberAnimation { target: halo; property: "ringOpacity"; from: 0.9; to: 0; duration: fx.dMid }
                }
                ParallelAnimation {
                    NumberAnimation { target: halo; property: "ringInset"; from: 0; to: 34; duration: fx.dMid * 1.4; easing.type: Easing.Bezier; easing.bezierCurve: fx.easeStandard }
                    NumberAnimation { target: halo; property: "ringWidth"; from: 4.5; to: 15; duration: fx.dMid * 1.4 }
                    NumberAnimation { target: halo; property: "ringOpacity"; from: 1.0; to: 0; duration: fx.dMid * 1.4 }
                }
            }
            NumberAnimation { target: halo; property: "glowOpacity"; from: 0; to: 1.0; duration: fx.dInstant }
            NumberAnimation { target: halo; property: "glowSpread"; from: 0; to: 22; duration: fx.dLong }
        }
        ParallelAnimation {
            NumberAnimation { target: beam; property: "opacity"; to: 0; duration: fx.dShort }
            NumberAnimation { target: halo; property: "glowOpacity"; to: 0; duration: fx.dMid }
        }
        ScriptAction { script: fx.finish() }
    }
}
