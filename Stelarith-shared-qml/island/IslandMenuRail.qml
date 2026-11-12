import QtQuick 2.15
import "."
pragma ComponentBehavior: Bound

// 第廿三批（2026-11-12 用户点单「迁移菜单到岛面右侧，必要时删除，可以堆叠菜单节省空间」）。
// 从 IslandRoot 的「⋯」弹层（108px 宽 + 投影/描边 + 二次点击 + 压内容）迁成右缘常驻竖排：
// 复用 exTitle.rightMargin 的 48px 让位带，纵向堆叠，不新增横向占用、不需额外点击。
// 单一真源：条目由 root.faceModel 喂入，本件只做「id → 全名」映射（不另建第二份面清单），
// 因此媒体/自动化等条件面增减时，右缘条与横滑切面永远一致（审计「同能力不同入口漂移」）。
// 唯一排除：id 2 历史面已按「删净」退役，即便 C++ 模型仍带旧项也不再显示（功能退役三件套）。
// 纯净 UI：不解析 JSON、不连网；点击只发 entryPicked(faceId)，由 IslandRoot 切面。
Item {
    id: rail
    readonly property int railW: 48
    readonly property int chipH: 22
    property var th: null
    property var faceModel: []
    property int currentFace: 0
    signal entryPicked(int faceId)

    readonly property var labels: ({0:"概览",7:"今天",1:"媒体",4:"批注",5:"设置",6:"自动化",8:"日期",9:"倒计时"})
    readonly property var entries: {
        var out = [];
        for (var i = 0; i < faceModel.length; ++i) {
            var e = faceModel[i];
            var fid = e.id;
            if (fid === 2) continue;
            out.push({ id: fid, label: labels[fid] !== undefined ? labels[fid] : (e.label || "") });
        }
        return out;
    }

    function pick(faceId) { rail.entryPicked(faceId) }

    width: rail.railW
    height: rail.entries.length * (rail.chipH + 2) + 6

    Rectangle {
        anchors.fill: parent
        radius: 10
        color: rail.th ? (rail.th.light ? Qt.rgba(1, 1, 1, 0.72) : Qt.rgba(0, 0, 0, 0.42))
                       : Qt.rgba(0, 0, 0, 0.2)
    }

    Column {
        id: railCol
        anchors.fill: parent
        anchors.margins: 3
        spacing: 2
        Repeater {
            model: rail.entries
            delegate: Rectangle {
                required property var modelData
                id: chip
                objectName: "railEntry_" + modelData.id
                width: parent.width
                height: rail.chipH
                radius: 6
                readonly property bool activeNow: modelData.id === rail.currentFace
                color: chip.activeNow
                       ? (rail.th ? (rail.th.light ? Qt.rgba(0, 0, 0, 0.14) : Qt.rgba(1, 1, 1, 0.20))
                                  : Qt.rgba(1, 1, 1, 0.2))
                       : (chipMa.containsMouse
                          ? (rail.th ? (rail.th.light ? Qt.rgba(0, 0, 0, 0.06) : Qt.rgba(1, 1, 1, 0.10))
                                     : Qt.rgba(1, 1, 1, 0.1))
                          : Qt.rgba(0, 0, 0, 0))
                Text {
                    anchors.centerIn: parent
                    text: modelData.label
                    color: chip.activeNow
                           ? (rail.th ? rail.th.fg : "#FAFAFA")
                           : (rail.th ? rail.th.sub : "#C8C8C8")
                    font.pixelSize: rail.th ? rail.th.fsNote : 12
                    font.weight: chip.activeNow ? Font.Medium : Font.Normal
                }
                MouseArea {
                    id: chipMa
                    objectName: "railMa_" + modelData.id
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: rail.pick(modelData.id)
                }
            }
        }
    }
}
