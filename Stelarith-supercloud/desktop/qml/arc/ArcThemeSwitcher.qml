// arc:ThemeSwitcher —— Buttons/ThemeSwitcher 真值移植。
// PART_Button/IconWrap/Icon/Text/Frame；:dark 切 Sun/Moon，IconOnlyExtent / IconTextGap。
import QtQuick 2.15
import "." as Arc

Item {
    id: root
    property var th: null
    property bool dark: false
    property bool iconOnly: false
    property string label: "Theme"
    signal changeRequested(bool nextDark)

    readonly property real _h: th.design("ControlSizeMD")
    readonly property real _ext: th.ct("ThemeSwitcher", "IconOnlyExtent")
    readonly property real _wrap: th.ct("ThemeSwitcher", "IconWrapExtent")
    readonly property real _gap: th.ct("ThemeSwitcher", "IconTextGap")
    readonly property real _rad: th.pad(th.ct("ThemeSwitcher", "IconOnlyRadius"))
    implicitWidth: iconOnly ? _ext : _row.implicitWidth + 24
    implicitHeight: _h
    width: implicitWidth; height: implicitHeight

    Rectangle {
        anchors.fill: parent
        radius: iconOnly ? root._rad : th.t4(th.design("RadiusControl"), 0)
        color: _ma.containsMouse ? th.c("SurfaceMuted") : th.c("Surface")
        border.width: th.t4(th.design("EdgeThickness"), 0)
        border.color: th.c("Border")
        Row {
            id: _row
            anchors.centerIn: parent; spacing: root._gap
            Item {
                width: root._wrap; height: root._wrap
                anchors.verticalCenter: parent.verticalCenter
                Arc.ArcIcon {
                    anchors.centerIn: parent; th: root.th
                    kind: root.dark ? "Sun" : "Moon"
                    width: 18; height: 18; color: th.c("Foreground")
                    rotation: root.dark ? 0 : -25
                    Behavior on rotation { NumberAnimation { duration: th.dur("Standard") } }
                }
            }
            Text { renderType: Text.NativeRendering; font.family: "Segoe UI"; 
                visible: !root.iconOnly
                anchors.verticalCenter: parent.verticalCenter
                text: root.dark ? "Light" : "Dark"
                color: th.c("Foreground"); font.pixelSize: th.design("TypeSM")
            }
        }
        MouseArea { id: _ma; anchors.fill: parent; hoverEnabled: true; onClicked: { root.dark = !root.dark; root.changeRequested(root.dark); } }
    }
}
