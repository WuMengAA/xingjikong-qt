// 星集控 · 视频播放适配器（公共资源）— 2026-11-18
// 位置：Stelarith-shared-qml/ui/，两端构建期拷到 qml/components/（被控端）与
// qml/Stelarith/components/（管理端）。两端共用同一份真源。
//
// 契约：QML 只画与发信号，不解码、不联网、不解析。
//   mode = "system"：点击 → openExternalRequested(source)，C++ 用系统默认播放器打开（当前被控端）。
//   mode = "ffmpeg"：C++ 用 FFmpeg（avdevice / avformat 采集，硬解 DXVA2/D3D11VA/NVDEC）
//                    解码，GPU 纹理直交 OpenGL 绘制；本组件只留状态与控件，视频表面由 C++ QQuickItem 提供。
// 所有读数由 C++ 注入；本文件不读本机时钟、不解析数据、不拼网络地址。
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
    property bool canSeek: false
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
