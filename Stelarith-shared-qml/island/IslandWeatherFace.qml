import QtQuick 2.15
import "."

// 状态栏 · 组件面板「天气」（2026-12-23）
// 只画 C++ panelSource.weatherInfo() 给好的展示串（§10.9）；
// weatherRevision 变化时重取，避免已展开的天气面停在旧快照。
Item {
    id: face

    property var th: null
    property var info: ({})
    readonly property int _rev: (typeof panelSource !== "undefined" && panelSource
                                  && panelSource.weatherRevision !== undefined)
                                 ? panelSource.weatherRevision : 0
    readonly property var curInfo: {
        const r = face._rev
        if (typeof panelSource !== "undefined" && panelSource && panelSource.weatherInfo)
            return panelSource.weatherInfo()
        return face.info || ({})
    }
    readonly property bool hasData: face.curInfo.present === true
    implicitWidth: content.implicitWidth
    implicitHeight: content.implicitHeight

    Row {
        id: content
        spacing: 10
        SvgIcon {
            anchors.verticalCenter: parent.verticalCenter
            name: face.curInfo.icon || "cloud"
            tint: face.th ? face.th.accent : "#D0BCFF"
            px: 30
        }
        Column {
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2
            Row {
                spacing: 8
                Text {
                    visible: !face.hasData
                    anchors.verticalCenter: parent.verticalCenter
                    text: "天气未设置"
                    color: face.th ? face.th.sub : "#C8C8C8"
                    font.pixelSize: face.th ? face.th.fsBodyLg : 15
                    font.weight: Font.Medium
                }
                Text {
                    visible: face.hasData
                    anchors.verticalCenter: parent.verticalCenter
                    text: face.curInfo.weather || ""
                    color: face.th ? face.th.fg : "#FAFAFA"
                    font.pixelSize: face.th ? face.th.fsBodyLg : 15
                    font.weight: Font.Medium
                }
                Text {
                    visible: face.hasData && face.curInfo.hasTemp === true
                    anchors.verticalCenter: parent.verticalCenter
                    text: face.curInfo.tempText || ""
                    color: face.th ? face.th.accent : "#D0BCFF"
                    font.pixelSize: 30
                    font.weight: Font.Medium
                }
            }
            Text {
                visible: face.hasData && (face.curInfo.detailText || "") !== ""
                text: face.curInfo.detailText || ""
                color: face.th ? face.th.sub : "#C8C8C8"
                font.pixelSize: face.th ? face.th.fsNote : 12
            }
            Text {
                visible: face.hasData && (face.curInfo.rainText || "") !== ""
                text: face.curInfo.rainText || ""
                color: face.th ? face.th.accent : "#D0BCFF"
                font.pixelSize: face.th ? face.th.fsNote : 12
            }
            Text {
                visible: face.hasData && (face.curInfo.alertText || "") !== ""
                text: face.curInfo.alertText || ""
                color: face.th ? face.th.accent : "#D0BCFF"
                font.pixelSize: face.th ? face.th.fsNote : 12
            }
        }
    }
}