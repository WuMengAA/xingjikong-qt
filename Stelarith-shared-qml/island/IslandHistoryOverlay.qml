// 灵动岛 · 历史通知浮层（2026-11-17 用户裁决恢复；共享 Arc 组件重构）
// 默认隐藏，点岛右上角铃铛/空白弹出；独立顶层 Window —— 岛本体窗口仅 320x56，内联浮层会被裁。
// 数据来自 bridge.history（C++ IslandBridge 已提供：id/title/desc/timeStr/timeFull/
// category/level/read/fromAdmin），点击行回调 bridge.showHistoryById。管理端无 history 时不加载本文件。
// 本文件随 island/ 构建期拷入 build/qml/island/，与 arclab/ 同级，故 import "../arclab"；
// 真源 Stelarith-shared-qml/island/ 下无此路径 —— qmllint 须针对 build/qml 跑。
import QtQuick 2.15
import QtQuick.Window 2.15
import "../arclab" as Arc
pragma ComponentBehavior: Bound

Window {
    id: win
    visible: false
    width: 380
    height: 470
    flags: Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint | Qt.Tool
    color: "transparent"

    property var bridgeRef: null
    property bool dark: false

    Arc.ArcTheme { id: at; dark: win.dark; accentIndex: 1 }

    // 定位到岛正下方（屏幕坐标由 IslandRoot.mapToGlobal 传入），贴岛且不出屏
    function open(gx, gy) {
        if (!win.bridgeRef || !win.bridgeRef.history) return
        win.x = Math.max(8, Math.min(gx - win.width / 2, Screen.width - win.width - 8))
        win.y = Math.min(gy + 8, Screen.height - win.height - 8)
        win.raise()
        win.visible = true
    }
    function close() { win.visible = false }

    Arc.ArcCard {
        anchors.fill: parent
        anchors.margins: 6
        th: at
        title: "历史通知"

        Flickable {
            id: flick
            width: parent.width
            height: 350
            clip: true
            contentWidth: width
            contentHeight: col.implicitHeight
            boundsBehavior: Flickable.StopAtBounds
            Column {
                id: col
                width: parent.width
                spacing: 6
                Repeater {
                    model: win.bridgeRef ? win.bridgeRef.history : []
                    delegate: Rectangle {
                        id: rowDel
                        required property var modelData
                        width: col.width
                        height: 58
                        radius: at.t4(at.design("RadiusControl"), 0)
                        color: ma.containsMouse ? at.c("SurfaceMuted") : at.c("Background")
                        // 未读点
                        Rectangle {
                            anchors.left: parent.left; anchors.leftMargin: 8
                            anchors.verticalCenter: parent.verticalCenter
                            width: 6; height: 6; radius: 3
                            color: at.a("accent")
                            visible: rowDel.modelData.read !== true
                        }
                        // 等级色竖条
                        Rectangle {
                            anchors.left: parent.left; anchors.leftMargin: 2
                            anchors.verticalCenter: parent.verticalCenter
                            width: 3; height: 26; radius: 1.5
                            visible: !!rowDel.modelData.level
                            color: (rowDel.modelData.level === "error" || rowDel.modelData.level === "urgent")
                                   ? at.c("Danger") : (rowDel.modelData.level === "warning" ? at.c("Warning") : at.a("accent"))
                        }
                        Column {
                            anchors.left: parent.left; anchors.leftMargin: 20
                            anchors.right: parent.right; anchors.rightMargin: 62
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 2
                            Text {
                                width: parent.width
                                text: rowDel.modelData.title || ""
                                color: at.c("Foreground")
                                font.pixelSize: at.design("TypeSM")
                                font.weight: rowDel.modelData.read !== true ? at.design("WeightMedium") : at.design("WeightRegular")
                                elide: Text.ElideRight
                            }
                            Text {
                                width: parent.width
                                text: rowDel.modelData.desc || ""
                                color: at.c("TextSecondary")
                                font.pixelSize: at.design("TypeXS")
                                elide: Text.ElideRight
                            }
                        }
                        Text {
                            anchors.right: parent.right; anchors.rightMargin: 8
                            anchors.top: parent.top; anchors.topMargin: 8
                            text: rowDel.modelData.timeStr || ""
                            color: at.c("TextMuted")
                            font.pixelSize: at.design("TypeXS")
                        }
                        MouseArea {
                            id: ma
                            anchors.fill: parent
                            hoverEnabled: true
                            onClicked: {
                                if (win.bridgeRef && win.bridgeRef.showHistoryById && rowDel.modelData.id)
                                    win.bridgeRef.showHistoryById(rowDel.modelData.id)
                            }
                        }
                    }
                }
                Text {
                    visible: !win.bridgeRef || !win.bridgeRef.history || win.bridgeRef.history.length === 0
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: "暂无历史通知"
                    color: at.c("TextMuted")
                    font.pixelSize: at.design("TypeSM")
                }
            }
        }

        footer: Row {
            spacing: 8
            Arc.ArcButton { th: at; text: "全部已读"; variant: "secondary"; size: "sm"; onClicked: { if (win.bridgeRef && win.bridgeRef.markAllHistoryRead) win.bridgeRef.markAllHistoryRead() } }
            Arc.ArcButton { th: at; text: "关闭"; variant: "ghost"; size: "sm"; onClicked: win.close() }
        }
        showFooter: true
    }
}
