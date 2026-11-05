import QtQuick
import QtQuick.Layouts
import QtShadcn

// 统计卡：一个数字 + 标签 + 语义色圆点，Dashboard 概览页用。
// 组合层（Composition）：只用 QtShadcn 的 Card/Label/StatusDot 零件，不自建第二套令牌。
ShadcnCard {
    id: root

    property string label: ""
    property string value: "0"
    property string hint: ""
    property int dotStatus: ShadcnStatusDot.Status.None

    size: ShadcnCard.Size.Small
    Layout.fillWidth: true
    Layout.preferredHeight: 112

    QtShadcnTheme { id: theme }

    ShadcnCardHeader {
        RowLayout {
            width: parent.width
            spacing: theme.spacingSm
            ShadcnStatusDot {
                status: root.dotStatus
                size: 8
                Layout.alignment: Qt.AlignVCenter
            }
            ShadcnLabel {
                text: root.label
                variant: ShadcnLabel.Variant.Muted
                size: ShadcnLabel.Size.Small
                Layout.fillWidth: true
            }
        }
    }

    ShadcnCardContent {
        Column {
            width: parent.width
            spacing: 4
            Text {
                text: root.value
                color: theme.foreground
                font.pixelSize: 28
                font.bold: true
            }
            Text {
                text: root.hint
                color: theme.mutedForeground
                font.pixelSize: 12
                wrapMode: Text.WordWrap
                width: parent.width
            }
        }
    }
}
