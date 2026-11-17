pragma ComponentBehavior: Bound
// ArcLabCampus.qml —— 校区绑定页。设备是主体；QML 只发绑定请求。
import QtQuick 2.15
import '.' as Arc

Flickable {
    id: root
    objectName: 'arclab.page.campus'
    property var th: null
    property var bundle: null
    property string selectedBase: ''
    signal bindCampusRequested(string base)
    contentWidth: width
    contentHeight: _col.implicitHeight + 24
    clip: true
    boundsBehavior: Flickable.StopAtBounds

    function syncSelection() {
        if (!root.bundle || !root.bundle.campus) return;
        var opts = root.bundle.campus.options;
        if (opts.length > 0) root.selectedBase = root.bundle.campus.currentBase || opts[0].value;
    }
    Component.onCompleted: syncSelection()
    onBundleChanged: syncSelection()

    Column {
        id: _col
        x: 28; y: 16; width: root.width - 56; spacing: 12

        Arc.ArcPageHeader {
            th: root.th
            title: '绑定校区'
            subtitle: '设备是主体，不绑定账号；校区清单由宿主注入，本页不连网、不猜地址。'
        }

        Arc.ArcCard {
            width: parent.width; th: root.th
            title: '校区服务选择'
            description: root.bundle ? root.bundle.campus.note : '等待宿主注入校区清单'
            Arc.ArcSelect {
                width: parent.width; th: root.th
                label: '校区服务'
                placeholder: '选择校区服务…'
                options: root.bundle ? root.bundle.campus.options : []
                value: root.selectedBase
                onActivated: function (v) { root.selectedBase = v }
            }
            Row {
                width: parent.width; spacing: 12
                Arc.ArcButton {
                    objectName: 'arclab.campus.bind'
                    th: root.th; text: '发起校区绑定'; variant: 'primary'; size: 'sm'
                    enabled: root.selectedBase !== ''
                    onClicked: root.bindCampusRequested(root.selectedBase)
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - 160
                    text: root.bundle ? root.bundle.campus.state + ' · ' + root.bundle.campus.evidence : '待绑定校区'
                    color: root.th.c('TextSecondary')
                    font.pixelSize: root.th.design('TypeSM')
                    font.family: 'Segoe UI'
                    elide: Text.ElideRight
                }
            }
        }

        Arc.ArcCard {
            width: parent.width; th: root.th
            title: '服务端钉死的校区清单'
            description: '这份清单来自宿主；改动不在 QML 里发生。'
            Arc.ArcTable {
                width: parent.width; height: 230; th: root.th
                caption: '校区清单 · 由宿主注入'
                emptyMessage: '没有可选校区服务'
                columns: [
                    { key: 'label', title: '校区名称' },
                    { key: 'value', title: '服务地址' }
                ]
                rows: root.bundle ? root.bundle.campus.options : []
            }
        }
    }
}
