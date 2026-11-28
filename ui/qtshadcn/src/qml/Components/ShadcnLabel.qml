// src/qml/Components/ShadcnLabel.qml
import QtQuick
import QtShadcn

// shadcn/ui 风格文本标签（M6）
// 用法:
//   ShadcnLabel { text: "标题" }
//   ShadcnLabel { text: "副标题"; size: ShadcnLabel.Size.Small }
//   ShadcnLabel { text: "必填"; variant: ShadcnLabel.Variant.Destructive }
Text {
    id: root

    enum Variant { Default, Muted, Destructive }
    enum Size { Small, Medium, Large }

    property int variant: ShadcnLabel.Variant.Default
    property int size: ShadcnLabel.Size.Medium

    QtShadcnTheme { id: theme }

    color: variant === ShadcnLabel.Variant.Muted ? theme.mutedForeground
         : variant === ShadcnLabel.Variant.Destructive ? theme.destructive
         : theme.foreground

    readonly property var _tier: size === ShadcnLabel.Size.Small ? theme.type.caption
                              : size === ShadcnLabel.Size.Large ? theme.type.display
                              : theme.type.body

    font.family: _tier.family
    font.pixelSize: _tier.pixelSize

    font.bold: size === ShadcnLabel.Size.Large
}
