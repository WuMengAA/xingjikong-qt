// IslandFaceLoader.qml —— 按面 id 取对应面组件（2026-11-03 · 行数门禁抽取）
// 轮播分页器与平铺网格共用同一份 id→Component 映射，避免 switch 写两遍漂移。
// components 由宿主注入：{ 7: compToday, 1: compMedia, ... }；未命中的 id 取不到 ⇒ Loader 空。
// 2026-12-16：补组件显示设置（IslandBarModel::barProps 经 faceList().props 下发）：
//   opacity → 整体透明度；visible=false → 显示空占位文案；enabled=false 已在 C++ faceList 过滤。
import QtQuick

Loader {
    id: faceLoader

    property int faceId: -1
    property string typeId: ""
    property var components: ({})
    property int scalePercent: 100
    property var faceProps: ({})
    // 设置面(5)内容更密，留白小一些（沿用原分页 delegate 的口径）
    property int sideMargin: faceId === 5 ? 14 : 10

    readonly property bool hidden: faceProps.visible === false
    readonly property real pOpacity: faceProps.opacity !== undefined
        ? Math.max(0.3, Math.min(1.0, faceProps.opacity / 100.0)) : 1.0
    readonly property string placeholderText:
        (faceProps.placeholder !== undefined && faceProps.placeholder !== null
         && String(faceProps.placeholder) !== "") ? String(faceProps.placeholder) : "已隐藏"

    anchors.margins: sideMargin
    opacity: pOpacity
    scale: scalePercent ? scalePercent / 100.0 : 1.0
    transformOrigin: Item.Center
    sourceComponent: hidden ? placeholderComp : ((typeId !== "" ? components[typeId] : undefined) ?? components[faceId] ?? null)

    Component {
        id: placeholderComp
        Item {
            anchors.fill: parent
            Text {
                anchors.centerIn: parent
                text: faceLoader.placeholderText
                color: (typeof root !== "undefined" && root.th) ? root.th.sub : "#8a8a8a"
                font.pixelSize: 13
            }
        }
    }
}