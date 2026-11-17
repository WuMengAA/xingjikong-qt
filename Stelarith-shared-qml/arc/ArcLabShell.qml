// ArcLabShell.qml —— 设备为中心的 arc 实验层（v0.6.72-arc-lab）
// 五个领域页 + 上游模板对照；上游 vendored arc 一件不改。
import QtQuick 2.15
import '.' as Arc
import 'ArcLabData.js' as Lab
import 'ArcLabHomeData.js' as HomeData

Item {
    id: root
    property var snapshot: ({})
    property bool startDark: true
    property int startAccent: 2
    property var labData: null
    property var homeData: null
    property string screen: 'device'  // device | campus | content | access | adapt | upstream
    signal back()
    signal bindCampusRequested(string base)
    signal openContentRequested(string kind)

    property alias deviceItem: home
    property alias campusItem: campusPage
    property alias contentItem: contentPage
    property alias accessItem: accessPage
    property alias adaptItem: adaptPage

    function rebuild() {
        var s = root.snapshot || {};
        root.labData = Lab.build(s);
        root.homeData = HomeData.build(s);
    }
    Component.onCompleted: rebuild()
    onSnapshotChanged: rebuild()

    Arc.ArcTheme { id: barTheme; dark: root.startDark; accentIndex: root.startAccent }

    Rectangle {
        id: bar
        width: root.width; height: 40
        color: barTheme.c('Background')
        z: 2
        Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: barTheme.c('BorderSubtle') }
        Row {
            anchors.left: parent.left; anchors.leftMargin: 14; anchors.verticalCenter: parent.verticalCenter; spacing: 10
            Arc.ArcButton {
                th: barTheme; objectName: 'arclab.back'; text: '返回现役界面'; variant: 'ghost'; size: 'sm'
                onClicked: root.back()
            }
            Arc.ArcSegmented {
                th: barTheme; width: 560; value: root.screen
                options: [
                    { value: 'device', label: '设备' },
                    { value: 'campus', label: '校区' },
                    { value: 'content', label: '内容' },
                    { value: 'access', label: '接入' },
                    { value: 'adapt', label: '验收' },
                    { value: 'upstream', label: '上游' }
                ]
                onActivated: function (v) { root.screen = v }
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: 'v0.6.72-arc-lab'
                color: barTheme.c('TextSecondary'); font.pixelSize: barTheme.design('TypeSM')
                font.family: 'Segoe UI'
            }
        }
        Row {
            anchors.right: parent.right; anchors.rightMargin: 14; anchors.verticalCenter: parent.verticalCenter; spacing: 8
            Arc.ArcThemeSwitcher { th: barTheme; dark: root.startDark; onChangeRequested: function (v) { root.startDark = v } }
            Arc.ArcSegmented {
                th: barTheme; width: 236; value: String(root.startAccent)
                options: [
                    { value: '0', label: '0' }, { value: '1', label: '1' },
                    { value: '2', label: '2' }, { value: '3', label: '3' },
                    { value: '4', label: '4' }, { value: '5', label: '5' },
                    { value: '6', label: '6' }, { value: '7', label: '7' }
                ]
                onActivated: function (v) { root.startAccent = parseInt(v) }
            }
        }
    }

    Arc.ArcLabHome {
        id: home
        visible: root.screen === 'device'
        width: root.width; height: root.height - 40; y: 40
        th: barTheme; bundle: root.homeData
    }

    Arc.ArcLabCampus {
        id: campusPage
        visible: root.screen === 'campus'
        width: root.width; height: root.height - 40; y: 40
        th: barTheme; bundle: root.homeData
        onBindCampusRequested: function (base) { root.bindCampusRequested(base) }
    }

    Arc.ArcLabContent {
        id: contentPage
        visible: root.screen === 'content'
        width: root.width; height: root.height - 40; y: 40
        th: barTheme; bundle: root.homeData
        onOpenContentRequested: function (kind) { root.openContentRequested(kind) }
    }

    Arc.ArcLabAccess {
        id: accessPage
        visible: root.screen === 'access'
        width: root.width; height: root.height - 40; y: 40
        th: barTheme; bundle: root.homeData
    }

    Arc.ArcLabAdaptation {
        id: adaptPage
        visible: root.screen === 'adapt'
        width: root.width; height: root.height - 40; y: 40
        th: barTheme; bundle: root.homeData
    }

    Arc.ArcAdminApp {
        id: admin
        visible: root.screen === 'upstream'
        width: root.width; height: root.height - 40; y: 40
        startDark: root.startDark; startAccent: root.startAccent; section: 'dashboard'
        customersData: root.labData ? root.labData.customers : []
        dashboardData: root.labData ? root.labData.dashboard : { kpis: [], days: [], revenue: [], previous: [], context: '' }
        workspaceData: root.labData ? root.labData.workspace : { name: '', seatLimit: 4, owner: '', ownerRole: '', members: [], invites: [], roles: [], permissionGroups: [] }
        billingData: root.labData ? root.labData.billing : { plan: '', seats: '', price: '', renews: '', paymentMethod: '', expires: '', billingEmail: '', invoices: [] }
    }
}
