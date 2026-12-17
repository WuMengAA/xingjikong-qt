import QtQuick 2.15

// 手 K 图标动效播放器：qrc:/motion/<name>.png 雪碧图（11×6 帧，2.2s@30fps，暖白 #FAFAFA）。
// 零占用约定：空闲不占图源、不跑任何定时器；play() 才加载图集，播完立即清空 source 释放。
Item {
    id: root
    property string name: ""
    property int px: 18
    property bool playing: false
    width: px
    height: px

    function play(iconName) {
        const n = iconName !== undefined ? iconName : name
        if (!n) return
        spr.stop()
        spr.source = "qrc:/motion/" + n + ".png"
        playing = true
        spr.start()
    }
    function stop() {
        spr.stop()
        playing = false
        spr.source = ""
    }

    AnimatedSprite {
        id: spr
        anchors.centerIn: parent
        width: root.px
        height: root.px
        frameWidth: 120
        frameHeight: 120
        frameCount: 66
        frameDuration: 33
        loops: 1
        interpolate: true
        visible: root.playing
        onFinished: {
            root.playing = false
            spr.source = ""
        }
    }
}