import QtQuick 2.15
import "."

// 灵动岛 · 收起条上的「身份标签」（2026-11-11 用户点单）
//
// 用户原话：「设备名称用一个标签隐藏起来，点击标签可以看它的具体信息。」
//
// ── 为什么单独成件 ─────────────────────────────────────────────────
//   IslandIdleFace.qml 已是 200 行（§10.5 红线，严格大于 200 才红），
//   原地加标签必然破线。按 §10.2「新代码进职能文件」抽出来，
//   顺带让「设备名怎么显示」只有一个地方可改。
//
// ── 为什么要把 UID 挡在岛面之外 ─────────────────────────────────────
//   未绑定班级时 className 里装的是**设备 UID**（形如 N7-20091211 的机器码），
//   直接平铺在岛面上既难读又和「星集控 ·」重复占地。
//   本件把真班级名（含中文）照常显示，UID 形状的短码降级成「未绑定」，
//   原始值只在设置页「设备」里可见 —— 用户要的就是「藏起来」。
//
// ── 数据不在这里算（§10.9）──────────────────────────────────────────
//   判据（含中文 = 真班级名 / 纯 ASCII 短码 = UID）放在宿主用 readonly 属性算好，
//   本件只按 bound 画两种态；点击也只调注入的钩子。
Item {
    id: chip

    property var    th: null
    /** 原始身份名。**可能是设备 UID**（未绑定班级时 className 装的就是机器码），
     *  所以判据放在本件里而不是宿主 —— 宿主只负责把 bridge.className 原样递进来。 */
    property string raw: ""

    /** 含中文 = 真班级名（「1班」「高一(3)班」）；纯 ASCII 短码 = 设备 UID，不上岛。 */
    readonly property bool bound: chip._isName(chip.raw)
    // 2026-12-13（用户点单「设备名称过于长了，占用了岛面大部分空间」）：
    // 原名「班级·咸林中学 2028届07班」15 字 ≈ 240px，左行吃掉整条岛三分之一。
    // 现在只留空格分隔后的**最后一段**（通常就是班级号），学校/校区不进岛面 ——
    // 完整归属仍可点标签进设置「设备」页看。无空格的老名照旧整段显示。
    readonly property string label: {
        if (!chip.bound) return "未绑定"
        const t = chip.raw.trim()
        const parts = t.split(/\s+/)
        const tail = parts.length > 1 ? parts[parts.length - 1] : t
        return tail.length >= 2 ? tail : t
    }

    // 判据单点。为什么用两个正则而不是字符串比较：
    //   班级名可能含中文/括号/数字（「一年级(3)班」），UID 恒为 ASCII 字母数字+连字符。
    function _isName(s) {
        const t = String(s || "").trim()
        if (t === "") return false
        if (/[\u4e00-\u9fa5]/.test(t)) return true     // 有汉字 ⇒ 班级名
        if (/^[A-Za-z0-9._-]{4,}$/.test(t)) return false // 纯 ASCII 短码 ⇒ UID
        return true
    }

    signal tapped()

    implicitWidth: txt.implicitWidth + 14
    implicitHeight: 18

    Rectangle {
        anchors.fill: parent
        radius: 9
        color: chip.th ? chip.th.surfaceVariant : "#2A2A2A"
        opacity: 0.85
    }

    Text {
        id: txt
        anchors.centerIn: parent
        text: chip.label
        color: chip.th ? (chip.bound ? chip.th.fg : chip.th.sub) : "#C8C8C8"
        font.pixelSize: chip.th ? chip.th.fsNote : 12
        elide: Text.ElideRight
        maximumLineCount: 1
    }

    // TapHandler 而非 MouseArea：外层整条 idleBarMA 也要接点击，
    // 两个 MouseArea 会互相吞；TapHandler 是「子件先抢」语义（同 IslandMinimizeButton）。
    // 2026-12-01：加手型光标 —— 用户要求「点未绑定区域进班级/设备信息」，
    // 没有光标提示的话没人会想到这枚小胶囊能点。
    TapHandler {
        acceptedButtons: Qt.LeftButton
        cursorShape: Qt.PointingHandCursor
        onTapped: chip.tapped()
    }
}
