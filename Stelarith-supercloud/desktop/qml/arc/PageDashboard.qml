// DashboardPage.axaml 的 QML 移植：标题块 → 4 列 MetricCard（间距 16）→ Card(Revenue) + LineChart PlotHeight 260。
import QtQuick 2.15
import "." as Arc

Flickable {
    id: root

    property var th: null
    property var model: null          // SampleData.dashboard()
    contentWidth: width
    contentHeight: _col.implicitHeight + 52
    clip: true
    boundsBehavior: Flickable.StopAtBounds

    Column {
        id: _col
        x: 28
        y: 24
        width: root.width - 56
        spacing: 20

        Arc.ArcPageHeader {
            th: root.th
            title: "Dashboard"
            subtitle: "How the business did over the last 30 days."
        }

        // 4 列指标卡
        Item {
            width: parent.width
            height: _grid.implicitHeight

            Grid {
                id: _grid
                width: parent.width
                columns: 4
                columnSpacing: 16
                rowSpacing: 16

                Repeater {
                    model: root.model ? root.model.kpis : []
                    delegate: Arc.ArcMetricCard {
                        required property var modelData
                        th: root.th
                        width: (_grid.width - 3 * 16) / 4
                        label: modelData.label
                        value: modelData.value
                        prefix: modelData.prefix
                        suffix: modelData.suffix
                        decimals: modelData.decimals
                        change: modelData.change
                        context: root.model ? root.model.context : ""
                        up: modelData.change.indexOf("-") !== 0
                        sparkValues: root.model ? root.model.revenue.slice(0, 30) : []
                    }
                }
            }
        }

        // Revenue 卡片 + 折线图
        Arc.ArcCard {
            width: parent.width
            th: root.th
            title: "Revenue"
            description: "This period against the one before."
            

            Column {
                id: _chartCol
                x: root.th.pad(root.th.n("card","ContentPadding"))
                y: root.th.pad(root.th.n("card","ContentPadding"))
                width: parent.width - 2 * root.th.pad(root.th.n("card","ContentPadding"))
                spacing: 12

                Item { width: 1; height: 0 }

                Arc.ArcLineChart {
                    th: root.th
                    width: parent.width
                    plotHeight: 260
                    days: root.model ? root.model.days : []
                    seriesList: root.model ? [
                        { name: "This period", values: root.model.revenue, dashed: false },
                        { name: "Previous period", values: root.model.previous, dashed: true }
                    ] : []
                }
            }
        }
    }
}
