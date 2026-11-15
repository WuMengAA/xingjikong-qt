// 内容区：状态条 + 页面 Loader + 错误条。
// 单独一个文件是为了让 Main.qml 只关心"外壳骨架"，不超过 200 行红线。
import QtQuick 2.15
import "arc" as Arc
import "pages" as Pages

Item {
    id: root

    property var th: null
    property string section: "overview"
    signal navigate(string key)

    property string toastText: ""
    property bool toastBad: false
    Connections {
        target: Backend
        function onOperationDone(kind, ok, message) {
            if (message === "") return
            root.toastText = message
            root.toastBad = !ok
            _toastTimer.restart()
        }
    }
    Timer {
        id: _toastTimer
        interval: root.toastBad ? 8000 : 4000
        onTriggered: root.toastText = ""
    }

    Column {
        anchors.fill: parent
        anchors.margins: 0
        spacing: 0

        // ── 状态条：三样读数，任何页面都看得到 ──
        Rectangle {
            width: parent.width
            height: 40
            color: root.th.c("Background")

            Row {
                anchors.left: parent.left
                anchors.leftMargin: 24
                anchors.verticalCenter: parent.verticalCenter
                spacing: 10

                Rectangle {
                    width: 8; height: 8; radius: 4
                    anchors.verticalCenter: parent.verticalCenter
                    color: Backend.cloud.running ? root.th.c("Success") : root.th.c("TextMuted")
                }
                Text {
                    renderType: Text.NativeRendering; font.family: "Microsoft YaHei"
                    anchors.verticalCenter: parent.verticalCenter
                    text: Backend.cloud.running
                          ? ("云端运行中 · pid " + Backend.cloud.pid + " · 端口 " + Backend.cloud.bindPort)
                          : "云端未运行"
                    color: root.th.c("TextSecondary")
                    font.pixelSize: root.th.design("TypeSM")
                }
                Text {
                    renderType: Text.NativeRendering; font.family: "Microsoft YaHei"
                    anchors.verticalCenter: parent.verticalCenter
                    visible: Backend.network.publicBase === ""
                    text: "· 对外地址未配置"
                    color: root.th.c("Warning")
                    font.pixelSize: root.th.design("TypeSM")
                }
            }

            Row {
                anchors.right: parent.right
                anchors.rightMargin: 24
                anchors.verticalCenter: parent.verticalCenter
                spacing: 8

                Text {
                    renderType: Text.NativeRendering; font.family: "Microsoft YaHei"
                    anchors.verticalCenter: parent.verticalCenter
                    visible: Backend.generatedAt !== ""
                    text: "读数时间 " + Backend.generatedAt.replace("T", " ")
                    color: root.th.c("TextMuted")
                    font.pixelSize: root.th.design("TypeXS")
                }
                Arc.ArcButton {
                    th: root.th
                    text: Backend.busy ? "刷新中…" : "刷新"
                    variant: "secondary"
                    size: "sm"
                    enabled: !Backend.busy
                    onClicked: Backend.refresh()
                }
            }
        }

        Rectangle { width: parent.width; height: 1; color: root.th.c("BorderSubtle") }

        // ── 错误条：只在这一层显示，页面里不再各写一遍 ──
        Rectangle {
            id: _errBox
            width: parent.width
            height: Backend.lastError === "" ? 0 : _err.implicitHeight + 20
            visible: height > 0
            color: root.th.fade(root.th.c("Danger"), 0.12)

            Text {
                id: _err
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.margins: 24
                wrapMode: Text.Wrap
                text: Backend.lastError
                color: root.th.c("Danger")
                font.pixelSize: root.th.design("TypeSM")
                font.family: "Microsoft YaHei"
                renderType: Text.NativeRendering
            }
        }

        // ── 操作提示：全局一个，任何页的动作都回这里 ──
        Rectangle {
            id: _toastBox
            width: parent.width
            height: root.toastText === "" ? 0 : 36
            visible: height > 0
            color: root.toastBad ? root.th.fade(root.th.c("Danger"), 0.14)
                                 : root.th.fade(root.th.c("Success"), 0.12)
            Text {
                anchors.centerIn: parent
                text: root.toastText
                color: root.toastBad ? root.th.c("Danger") : root.th.c("Success")
                font.pixelSize: root.th.design("TypeSM")
                font.family: "Microsoft YaHei"
                renderType: Text.NativeRendering
            }
        }

        // ── 页面 ──
        Loader {
            id: page
            width: parent.width
            height: parent.height - 41
                     - (Backend.lastError === "" ? 0 : _errBox.height)
                     - (root.toastText === "" ? 0 : _toastBox.height)
            sourceComponent: root.section === "setup" ? _setup
                           : root.section === "enroll" ? _enroll
                           : root.section === "doctor" ? _doctor
                           : root.section === "logs" ? _logs
                           : root.section === "network" ? _network
                           : root.section === "tokens" ? _tokens
                           : root.section === "backup" ? _backup
                           : _overview
            onLoaded: if (item) { item.th = root.th; if (item.navigate) item.navigate.connect(root.navigate) }
        }
    }

    Component { id: _overview; Pages.OverviewPage { th: root.th } }
    Component { id: _setup;    Pages.SetupPage    { th: root.th } }
    Component { id: _enroll;   Pages.EnrollPage   { th: root.th } }
    Component { id: _doctor;   Pages.DoctorPage   { th: root.th } }
    Component { id: _logs;     Pages.LogsPage     { th: root.th } }
    Component { id: _network;  Pages.NetworkPage  { th: root.th } }
    Component { id: _tokens;   Pages.TokensPage   { th: root.th } }
    Component { id: _backup;   Pages.BackupPage   { th: root.th } }
}
