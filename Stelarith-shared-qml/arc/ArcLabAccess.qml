pragma ComponentBehavior: Bound
// ArcLabAccess.qml —— 接入边界。老师扫码只用于绑定班级。
import QtQuick 2.15
import '.' as Arc

Flickable {
    id: root
    objectName: 'arclab.page.access'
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
            title: '接入边界'
            subtitle: '设备可随时注册绑定校区；老师扫码只是把设备归到班级。'
        }

        Arc.ArcCard {
            width: parent.width; th: root.th
            title: '允许什么 / 关闭什么'
            description: 'NIST least privilege：只授予完成任务所必需的最小权限。'
            Arc.ArcLabScope {
                objectName: 'arclab.access.scope'
                width: parent.width; th: root.th
                scope: root.bundle ? root.bundle.scope : []
            }
        }

        Arc.ArcCard {
            width: parent.width; th: root.th
            title: '接入口径'
            description: '管理端只陪跑，不做设备身份真源。'
            Column {
                width: parent.width; spacing: 6
                Repeater {
                    model: [
                        '设备默认独立运行，不依赖管理端在场。',
                        '不绑定账号；设备本身就是一台随时可以注册绑定的状态。',
                        '需要绑定校区；绑定动作由 C++ / 后端执行。',
                        '接受班级相关内容；课表数据由专人系统提供。',
                        '老师扫码仅作 class-scan 绑定班级，不给超管 / 批量 / 建班。',
                        'QML 纯净 UI：不连网、不解析 JSON、不读本机时钟。'
                    ]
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
