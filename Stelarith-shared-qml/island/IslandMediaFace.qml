import QtQuick 2.15
import "."

// 灵动岛 · 媒体面（2026-11-01 从 IslandRoot 内联抽出，供分页器做独立页）
//
// 纯排版：数据全由调用方传入（root 的 face* 属性 / faceTimeText()）。
// ⚠️ 依赖显式声明成 property —— 隐式作用域不跟着搬进独立文件（D 档拆分踩过）。
Item {
    id: f

    property var th: null
    property bool useLocal: true
    property string title: ""
    property string artist: ""
    property real dur: 0
    property real pos: 0
    property string timeText: ""
    property string next: ""

    // 2026-12-15：进度条开关接上 island_tune（面 1 → showProgress）。
    // ⚠️ 此前这个开关是只写不读的死控件：拨完岛上纹丝不动，所以这里必须真的控住可见性。
    // islandTune 是被控端注册的 context property；管理端没有 ⇒ typeof 守卫，缺省按显示。
    // tuneTick：面板改配置后 islandTune 发 tunedChanged，自增它才会让下面绑定重算
    // （Q_INVOKABLE 取值不会自己感知变化，这正是「设置了没反应」的成因）。
    property int tuneTick: 0
    Connections {
        target: (typeof islandTune !== "undefined") ? islandTune : null
        enabled: target !== null
        function onTunedChanged() { f.tuneTick++ }
    }
    readonly property bool showProgress: { f.tuneTick
        return (typeof islandTune === "undefined")
               || islandTune.valueOf(1, "showProgress") !== "off" }

    SvgIcon {
        id: icon
        name: "music"
        tint: f.th ? f.th.accent : "#6750A4"
        px: 18
        anchors.left: parent.left
        anchors.top: parent.top
    }
    Text {
        anchors.left: icon.right
        anchors.leftMargin: 6
        anchors.verticalCenter: icon.verticalCenter
        text: f.useLocal ? "本机播放" : "VoiceHub"
        color: f.th ? f.th.sub : "#6E6E6E"
        font.pixelSize: 10
    }
    Text {
        id: titleT
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: icon.bottom
        anchors.topMargin: 6
        text: f.title || "正在播放"
        color: f.th ? f.th.fg : "#161616"
        font.pixelSize: 19
        font.weight: Font.Bold
        elide: Text.ElideRight
        maximumLineCount: 2
        wrapMode: Text.WrapAnywhere
    }
    Text {
        id: artistT
        visible: f.artist !== ""
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: titleT.bottom
        anchors.topMargin: 2
        text: f.artist
        color: f.th ? f.th.sub : "#6E6E6E"
        font.pixelSize: f.th ? f.th.fsNote : 12
        elide: Text.ElideRight
    }
    Rectangle {
        id: bar
        visible: f.showProgress
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: timeT.top
        anchors.bottomMargin: 4
        height: 4
        radius: 2
        color: f.th ? (f.th.light ? Qt.rgba(0, 0, 0, 0.10) : Qt.rgba(1, 1, 1, 0.14))
                    : Qt.rgba(0, 0, 0, 0.10)
        Rectangle {
            width: f.dur > 0 ? Math.max(0, Math.min(1, f.pos / f.dur)) * parent.width : 0
            height: parent.height
            radius: 2
            color: f.th ? f.th.accent : "#6750A4"
        }
    }
    Text {
        id: timeT
        // 时间读数与进度条是一对（选项文案：关闭后只显示曲名与歌手）⇒ 一起关
        visible: f.showProgress
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: nextT.visible ? nextT.top : parent.bottom
        anchors.bottomMargin: nextT.visible ? 2 : 0
        text: f.timeText
        color: f.th ? f.th.sub : "#6E6E6E"
        font.pixelSize: 11
    }
    Text {
        id: nextT
        visible: f.next !== ""
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.rightMargin: 44
        anchors.bottom: parent.bottom
        text: "接下来：" + f.next
        color: f.th ? f.th.sub : "#6E6E6E"
        font.pixelSize: 11
        elide: Text.ElideRight
    }
}
