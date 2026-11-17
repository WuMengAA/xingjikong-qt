pragma ComponentBehavior: Bound
// ArcLabHome.qml —— 设备首页。不显示营收、不画课表、不绑定账号。
import QtQuick 2.15
import '.' as Arc

Flickable {
    id: root
    objectName: 'arclab.page.device'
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
            title: '设备运行首页'
            subtitle: '不绑定账号 · 随时可注册绑定校区 · 接受班级相关内容'
        }

        Row {
            width: parent.width; spacing: 12
            Repeater {
                model: root.bundle ? root.bundle.tiles : []
                delegate: Arc.ArcCard {
                    id: tile
                    required property var modelData
                    width: (parent.width - 36) / 4
                    th: root.th
                    title: tile.modelData.label
                    description: tile.modelData.note
                    Text {
                        width: parent.width
                        text: tile.modelData.value
                        color: tile.modelData.ok ? root.th.c('Success') : root.th.c('Warning')
                        font.pixelSize: root.th.design('TypeLG')
                        font.weight: root.th.design('WeightMedium')
                        font.family: 'Segoe UI'
                    }
                }
            }
        }

        Row {
            width: parent.width; spacing: 12
            Arc.ArcCard {
                width: (parent.width - 12) * 0.58
                th: root.th
                title: '校区绑定阶段'
                description: root.bundle ? root.bundle.campus.evidence : '等待宿主注入设备状态'
                Column {
                    width: parent.width; spacing: 6
                    Repeater {
                        model: root.bundle ? root.bundle.steps : []
                        delegate: Rectangle {
                            id: step
                            required property var modelData
                            width: parent.width; height: 44; radius: 5
                            color: root.th.c('SurfaceMuted')
                            Text {
                                anchors.left: parent.left; anchors.leftMargin: 10; anchors.verticalCenter: parent.verticalCenter
                                text: step.modelData.title
                                color: root.th.c('Foreground')
                                font.pixelSize: root.th.design('TypeSM')
                                font.family: 'Segoe UI'
                            }
                            Text {
                                anchors.right: parent.right; anchors.rightMargin: 10; anchors.verticalCenter: parent.verticalCenter
                                text: step.modelData.state
                                color: root.th.c('TextSecondary')
                                font.pixelSize: root.th.design('TypeXS')
                                font.family: 'Segoe UI'
                            }
                        }
                    }
                }
            }
            Arc.ArcCard {
                width: (parent.width - 12) * 0.42
                th: root.th
                title: '最小权限链'
                description: 'NIST least privilege：够用就停，不把超管带进教室'
                Arc.ArcLabScope {
                    id: homeScope
                    objectName: 'arclab.home.scope'
                    width: parent.width; th: root.th
                    scope: root.bundle ? root.bundle.scope : []
                }
            }
        }

        Arc.ArcCard {
            width: parent.width; th: root.th
            title: '行业形状与诚实边界'
            description: '这页只搬行业形状，不搬行业假数据'
            Column {
                width: parent.width; spacing: 2
                Repeater {
                    model: root.bundle ? root.bundle.notes : []
                    delegate: Text {
                        required property string modelData
                        width: parent.width; wrapMode: Text.WordWrap
                        text: '· ' + modelData
                        color: root.th.c('TextSecondary')
                        font.pixelSize: root.th.design('TypeSM')
                        font.family: 'Segoe UI'
                    }
                }
            }
        }
    }
}
