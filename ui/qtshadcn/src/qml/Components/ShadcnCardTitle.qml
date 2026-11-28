import QtQuick
import QtShadcn

// 卡片标题：text-base(16px) + font-medium，对齐 shadcn cn-card-title
Text {
    id: root

    QtShadcnTheme { id: theme }

    color: theme.cardForeground
    font.family: theme.type.title.family
    font.pixelSize: theme.type.title.pixelSize
    font.weight: theme.type.title.weight
}
