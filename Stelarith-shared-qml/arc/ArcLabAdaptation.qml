pragma ComponentBehavior: Bound
// ArcLabAdaptation.qml —— 25% 验收口径：17 个上游导航域接管 5 个。
import QtQuick 2.15
import '.' as Arc

Flickable {
    id: root
    objectName: 'arclab.page.adapt'
    property var th: null
    property var bundle: null
    contentWidth: width
    contentHeight: _col.implicitHeight + 24
    clip: true
    boundsBehavior: Flickable.StopAtBounds

    Column {
        id: _col
        x: 28; y: 16; width: root.width - 56; spacing: 12

        Arc.ArcPageHeader {
            th: root.th
            title: '适配验收'
            subtitle: '实验性移植版按版本号命名；上游模板保留作对照。'
        }

        Arc.ArcCard {
            width: parent.width; th: root.th
            title: '完成度'
            description: '不按「像不像」打分，按可验的真屏幕数打分。'
            Text {
                width: parent.width
                text: root.bundle ? root.bundle.adapted + ' / ' + root.bundle.total + ' · ' + root.bundle.percent : '5 / 17 · 29.4%'
                color: root.th.c('Success')
                font.pixelSize: root.th.design('Type3XL')
                font.weight: root.th.design('WeightMedium')
                font.family: 'Segoe UI'
            }
            Text {
                width: parent.width; wrapMode: Text.WordWrap
                text: '判据：每页真实例化、真注入、双端一致、截图可验。生产主壳未替换；课表数据由专人负责。'
                color: root.th.c('TextSecondary')
                font.pixelSize: root.th.design('TypeSM')
                font.family: 'Segoe UI'
            }
        }

        Arc.ArcCard {
            width: parent.width; th: root.th
            title: '已接管的 5 个上游导航域'
            description: 'Dashboard / Customers / Team / Billing / Settings → 设备中心五页。'
            Arc.ArcTable {
                objectName: 'arclab.adapt.table'
                width: parent.width; height: 300; th: root.th
                caption: '5/17 逐屏判据'
                emptyMessage: '没有适配记录'
                columns: [
                    { key: 'upstream', title: '上游域' },
                    { key: 'page', title: '领域页' },
                    { key: 'evidence', title: '真证据' },
                    { key: 'judge', title: '判据' }
                ]
                rows: root.bundle ? root.bundle.domains : []
            }
        }
    }
}
