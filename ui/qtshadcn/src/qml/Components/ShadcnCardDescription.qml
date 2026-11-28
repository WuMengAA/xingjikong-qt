import QtQuick
import QtShadcn

// 卡片描述：text-sm(14px) + mutedForeground，对齐 shadcn cn-card-description
Text {
    id: root

    QtShadcnTheme { id: theme }

    color: theme.mutedForeground
    font.family: theme.type.body.family
    font.pixelSize: theme.type.body.pixelSize
    wrapMode: Text.WordWrap
}
