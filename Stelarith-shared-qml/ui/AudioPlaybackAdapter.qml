// 星集控 · 音视频播放适配器（公共资源）— 2026-11-22 统一版
// 位置：Stelarith-shared-qml/ui/，两端构建期拷到 qml/components/（被控端）与
// qml/Stelarith/components/（管理端）。两端共用同一份真源。
//
// 与 VideoPlaybackAdapter.qml **同一套契约与属性名**（鱼片点单「视频、音频使用统一一下」）：
//   source / mode / title / playing / position / duration / positionText / durationText /
//   errorText / canSeek + playRequested(source) / pauseRequested() / seekRequested(pos) /
//   openExternalRequested(source)，连 UI 排布都一致。差别只在音频没有画面：
//   video 的 mode="ffmpeg" 时由 C++ VideoSurface 提供画面；audio 的 mode="ffmpeg" 时
//   由 C++ AudioDecoder→AudioPlayer 提供声音（同一 FFmpeg 底座，open→decode→close 同形）。
// 契约：QML 只画与发信号，不解码、不联网、不解析；所有读数由 C++ 注入。
pragma ComponentBehavior: Bound
import QtQuick 2.15

Item {
    id: root

    property string source: ""
    property string mode: "system"          // system | ffmpeg
    property string title: ""
    property bool playing: false
    property real position: 0
    property real duration: 0
    property string positionText: ""
    property string durationText: ""
    property string errorText: ""
    property bool canSeek: false            // 音频解码器暂不暴露 seek：契约保留，C++ 未实现时恒 false
    property color fg: "#1B1B1F"
    property color muted: "#6B6B76"
    property color surface: "#F2F2F7"
    property color accent: "#2FB8C6"

    signal playRequested(string source)
    signal pauseRequested()
    signal seekRequested(real position)
    signal openExternalRequested(string source)

    implicitWidth: 320
    implicitHeight: col.implicitHeight + 16

    Column {
        id: col
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.margins: 8
        spacing: 8

        Text {
            width: parent.width
            text: root.title
            color: root.fg
            font.pixelSize: 14
            font.weight: Font.Medium
            elide: Text.ElideRight
        }

        // 音频波形条：与视频的进度轨同位置同尺寸，播放时按 position 填色
        Rectangle {
            id: track
            width: parent.width
            height: 4
            radius: 2
            color: root.surface
            Rectangle {
                width: root.duration > 0 ? track.width * Math.min(1, root.position / root.duration) : 0
                height: track.height
                radius: track.radius
                color: root.accent
            }
            MouseArea {
                anchors.fill: parent
                enabled: root.canSeek
                onClicked: root.seekRequested(root.duration * mouseX / width)
            }
        }

        Row {
            spacing: 12
            Text { text: root.positionText; color: root.fg; font.pixelSize: 12 }
            Text { text: root.durationText; color: root.muted; font.pixelSize: 12 }
        }

        Text {
            width: parent.width
            visible: root.errorText !== ""
            text: root.errorText
            color: "#C62828"
            font.pixelSize: 12
            wrapMode: Text.WordWrap
        }

        Row {
            spacing: 8
            Rectangle {
                width: 88; height: 32; radius: 16; color: root.accent
                Text {
                    anchors.centerIn: parent
                    text: root.mode === "system" ? "系统播放" : (root.playing ? "暂停" : "播放")
                    color: "#FFFFFF"
                    font.pixelSize: 12
                }
                MouseArea {
                    anchors.fill: parent
                    onClicked: {
                        if (root.mode === "system") root.openExternalRequested(root.source)
                        else if (root.playing) root.pauseRequested()
                        else root.playRequested(root.source)
                    }
                }
            }
        }
    }
}
