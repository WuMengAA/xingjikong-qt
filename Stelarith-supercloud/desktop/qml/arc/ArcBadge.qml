// arc:Badge —— Avatars/Badge 真源码移植（BadgeToken.cs 24 键 + BadgeTheme.axaml 四类 tone）。
// 高 MD26/SM22，RadiusPill；success/info(accent)/warning/danger/neutral 五 tone，
// 真源码 SuccessBackground/SuccessBorder 等直接取 ct()；补 icon 槽与 hover 态。
import QtQuick 2.15
import "." as Arc

Item {
    id: root
    property var th: null
    property string text: ""
    property string tone: "neutral"   // neutral | success | info | warning | danger | accent
    property bool small: false
    property string icon: ""

    readonly property real _h: small ? th.ct("Badge", "PillHeightSM") : th.ct("Badge", "PillHeightMD")
    readonly property real _px: th.t4(th.ct("Badge", small ? "InlinePaddingSM" : "InlinePaddingMD"), 0)
    readonly property real _gap: th.ct("Badge", small ? "ContentGapSM" : "ContentGapMD")
    readonly property real _edge: th.t4(th.design("EdgeThickness"), 0)
    readonly property string _toneKey: tone.charAt(0).toUpperCase() + tone.substring(1)
    readonly property bool _neutral: tone === "neutral" || tone === "accent" || tone === "info"

    readonly property color _bg: root._neutral
        ? (tone === "accent" || tone === "info" ? th.a("subtle") : (ma.containsMouse ? th.ct("Badge", "NeutralHoverBackground") : th.c("SurfaceMuted")))
        : th.ct("Badge", _toneKey + (ma.containsMouse && !small ? "HoverBackground" : "Background"))
    readonly property color _bd: root._neutral
        ? (tone === "accent" || tone === "info" ? th.fade(th.a("accent"), th.ct("Badge", "InfoRingOpacity"))
            : (ma.containsMouse ? th.ct("Badge", "NeutralHoverBorder") : th.c("Border")))
        : th.ct("Badge", _toneKey + (ma.containsMouse && !small ? "HoverBorder" : "Border"))
    readonly property color _fg: tone === "success" ? th.c("Success")
                                : tone === "warning" ? th.c("Warning")
                                : tone === "danger" ? th.c("Danger")
                                : (tone === "accent" || tone === "info") ? th.c("AccentStrong")
                                : th.c("TextSecondary")

    implicitWidth: _row.implicitWidth + 2 * _px
    implicitHeight: _h
    width: implicitWidth; height: implicitHeight

    Rectangle {
        anchors.fill: parent
        radius: parent.height / 2
        color: root._bg
        border.width: root._edge
        border.color: root._bd
        Behavior on color { ColorAnimation { duration: th.dur("Instant") } }

        Row {
            id: _row
            anchors.centerIn: parent
            spacing: root._gap
            Arc.ArcIcon {
                visible: root.icon !== ""
                anchors.verticalCenter: parent.verticalCenter
                th: root.th; kind: root.icon; color: root._fg
                width: 12; height: 12
            }
            Text { renderType: Text.NativeRendering; font.family: "Segoe UI"; 
                anchors.verticalCenter: parent.verticalCenter
                text: root.text
                color: root._fg
                font.pixelSize: root.small ? root.th.ct("Badge", "LabelFontSizeSM") : root.th.design("TypeXS")
                font.weight: root.th.design("WeightMedium")
            }
        }
        MouseArea { id: ma; anchors.fill: parent; hoverEnabled: true }
    }
}

