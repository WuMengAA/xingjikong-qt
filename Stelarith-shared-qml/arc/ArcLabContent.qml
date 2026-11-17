pragma ComponentBehavior: Bound
// ArcLabContent.qml —— 班级相关内容接收状态。课表由专人系统下发，本页只展示。
import QtQuick 2.15
import '.' as Arc

Flickable {
    id: root
    objectName: 'arclab.page.content'
    property var th: null
    property var bundle: null
    signal openContentRequested(string kind)
    contentWidth: width
    contentHeight: _col.implicitHeight + 24
    clip: true
    boundsBehavior: Flickable.StopAtBounds

    function activate(index) {
        if (!root.bundle || !root.bundle.contents) return;
        if (index < 0 || index >= root.bundle.contents.length) return;
        root.openContentRequested(root.bundle.contents[index].kind);
    }

    Column {
        id: _col
        x: 28; y: 16; width: root.width - 56; spacing: 12

        Arc.ArcPageHeader {
            th: root.th
            title: '班级内容'
            subtitle: '设备绑定校区后接受班级相关内容；不生成档案、不编课表、不连网。'
        }

        Arc.ArcCard {
            width: parent.width; th: root.th
            title: '已收到的内容状态'
            description: '课表、通知、作息、科目与组件配置都只是「接收状态」，数据由专人系统提供。'
            Arc.ArcTable {
                objectName: 'arclab.content.table'
                width: parent.width; height: 320; th: root.th
                caption: '班级相关内容 · 宿主注入'
                emptyMessage: '还没有班级相关内容'
                columns: [
                    { key: 'kind', title: '类型' },
                    { key: 'title', title: '名称' },
                    { key: 'source', title: '来源' },
                    { key: 'scope', title: '范围' },
                    { key: 'state', title: '状态' },
                    { key: 'at', title: '时间' }
                ]
                rows: root.bundle ? root.bundle.contents : []
                onRowActivated: function (index) { root.activate(index) }
            }
            Arc.ArcEmptyState {
                width: parent.width; height: 230; th: root.th
                icon: 'ListChecks'
                visible: !root.bundle || root.bundle.contents.length === 0
                title: '还没有班级相关内容'
                description: '设备绑定校区后接收；本页不连网、不生成档案。'
            }
            Arc.ArcButton {
                objectName: 'arclab.content.more'
                th: root.th; text: '查看第一条接收说明'; variant: 'secondary'; size: 'sm'
                enabled: root.bundle && root.bundle.contents.length > 0
                onClicked: root.activate(0)
            }
        }

        Text {
            width: parent.width; wrapMode: Text.WordWrap
            text: '· 课表由专人系统下发；这里只展示接收状态，不承担课表数据闭环。'
            color: root.th.c('TextMuted')
            font.pixelSize: root.th.design('TypeXS')
            font.family: 'Segoe UI'
        }
    }
}
