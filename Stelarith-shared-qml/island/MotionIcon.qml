import QtQuick 2.15
import QtQuick.Effects

// 手 K 图标动效播放器：qrc:/motion/<name>.png 雪碧图（11×6 帧，2.2s@30fps，暖白 #FAFAFA）。
// 零占用约定：空闲不占图源、不跑任何定时器；play() 才加载图集，播完立即清空 source 释放。
// 非暖白底色/强调色用 MultiEffect 着色；默认暖白直接画，不额外开图层。
Item {
    id: root
    property string name: ""
    property int px: 18
    property color tint: "#FAFAFA"
    property bool playing: false
    width: px
    height: px

    // 与 resources/motion 下 46 张雪碧图一一对应；清单外图标静退回 SvgIcon。
    readonly property var _motionSet: ({
        "ban": true, "bell": true, "book-open": true, "calendar": true,
        "check": true, "chevron-right": true, "circle": true, "circle-check": true,
        "circle-dashed": true, "clock": true, "download": true, "eye": true,
        "floppy-disk": true, "folder": true, "gift": true, "heart": true,
        "hourglass": true, "house": true, "info": true, "layers": true,
        "layout-grid": true, "list": true, "lock": true, "mic": true,
        "microphone": true, "monitor": true, "music": true, "pencil": true,
        "play": true, "power": true, "radio": true, "refresh-cw": true,
        "rocket": true, "search": true, "send": true, "settings": true,
        "sliders": true, "speaker": true, "square": true, "triangle-alert": true,
        "users": true, "video": true, "volume-2": true, "wifi": true,
        "wrench": true, "x": true
    })
    readonly property bool _isWarm: tint.r > 0.97 && tint.g > 0.97 && tint.b > 0.97

    function hasMotion(iconName) {
        return !!_motionSet[iconName]
    }
    function play(iconName) {
        const n = iconName !== undefined ? iconName : name
        if (!n || !hasMotion(n)) { stop(); return false }
        spr.stop()
        spr.source = "qrc:/motion/" + n + ".png"
        playing = true
        spr.start()
        return true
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
        layer.enabled: root.playing && !root._isWarm
        layer.effect: MultiEffect {
            colorization: 1.0
            colorizationColor: root.tint
        }
        onFinished: {
            root.playing = false
            spr.source = ""
        }
    }
}