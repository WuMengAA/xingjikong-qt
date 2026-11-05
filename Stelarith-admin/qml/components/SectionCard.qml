import QtQuick
import QtQuick.Layouts
import QtShadcn

// 区块卡：带标题/描述的通用容器。页面里的每个功能块都套它，保证视觉同源。
//
// 注意：这里**不覆盖** default property。ShadcnCard 的 default = content(contentColumn.data)，
// 组件文件内声明的 ShadcnCardHeader 与使用者在页面里写的子对象都进 contentColumn，
// 由内部 Column 垂直排列（间距 = padding）。覆盖 default 成 alias 到某个内部 id.data
// 会让「组件内声明的子对象」也落进那个 id，形成自引用，是必须避开的坑。
ShadcnCard {
    id: root

    property string title: ""
    property string description: ""

    Layout.fillWidth: true

    ShadcnCardHeader {
        ShadcnCardTitle { text: root.title }
        ShadcnCardDescription {
            text: root.description
            visible: root.description !== ""
        }
    }
}
