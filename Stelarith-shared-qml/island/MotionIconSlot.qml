import QtQuick 2.15
import "."

// 静态 SVG 与手 K 动效的统一图标位：播放时显示雪碧图，其余时刻/清单外图标静退回 SvgIcon。
// 尺寸由 px 决定，调用方的锚点、居中与位移绑定保持不变；播完自动释放图集。
Item {
    id: root
    property string name: ""
    property int px: 18
    property color tint: "#FAFAFA"
    readonly property bool playing: motion.playing
    width: px
    height: px

    function play(iconName) {
        return motion.play(iconName !== undefined ? iconName : name)
    }
    function stop() { motion.stop() }

    SvgIcon {
        anchors.centerIn: parent
        visible: !motion.playing
        name: root.name
        tint: root.tint
        px: root.px
    }
    MotionIcon {
        id: motion
        anchors.centerIn: parent
        px: root.px
        tint: root.tint
    }
}