import QtQuick 2.15
import "."

// 状态栏 · 展开态通知头部（渠道标签 + 标题 + 时间 + 富文本描述）。
Item {
    id: head
    property var host: null
    property var bridgeRef: host ? host.bridgeRef : null
    readonly property real titleHeight: exTitle.height
    readonly property real descHeight: exDesc.height
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.top: parent.top
    height: exDesc.y + exDesc.height

            // 展开态渠道标签（2026-10-27 · F 收尾第 2 项）：标题**正上方**一行。
            // ⚠️ 必须有条件地让位：exTitle 的 topMargin 跟着它切（2 ↔ 26）。
            //    不用 visible:false 的"幽灵占位"——锚链对不可见 item 依然起效
            //    （stList 那条注释记的坑同源），否则无渠道的通知会被顶下去 22px。
            IslandChannelChip {
                id: exChannel
                visible: host._channel !== ""
                th: host.th
                text: host._channel
                anchors.left: parent.left
                anchors.top: parent.top
            }

            Text {
                id: exTitle
                // 组件2：搜索页打开时隐藏大标题并**清零高度**——visible:false 不减
                // 几何，锚链（exDesc/stList/mediaRow…）照旧从它底部起算会把下面
                // 全顶下去（2026-10-15 实测：隐藏不零高 = 搜索页底边被裁 35px）。
                // 歌名在 mediaRow（"正在播放 晴天 - 周杰伦"）仍有，不丢信息。
                // 组件3：投稿页同款让位。
                visible: !host.searchPageOn && !host.submitPageOn
                height: (host.searchPageOn || host.submitPageOn) ? 0 : implicitHeight
                anchors.left: parent.left
                // 2026-10-17：右上角给时间让位（展开态看详情时更需要知道几点来的）
                anchors.right: host._showNoticeTime ? exTime.left : parent.right
                anchors.rightMargin: host._showNoticeTime ? 8 : 48
                anchors.top: parent.top
                // 2026-10-27：有渠道标签时下移 24（标签 16 + 8 间距）；无标签回到 2
                anchors.topMargin: exChannel.visible ? 24 : 2
                text: bridgeRef ? bridgeRef.title : ""
                color: host.th.fg
                // #330：多界面开面时标题**压到 20px 单行** —— 面面板要吃内容区，
                // 128px 的自适应大字标题会把面板挤成一条缝（2026-10-17 截图实证）。
                // 2026-10-31 · 苹果式极简：面签已删、facesOn 恒真（概/态/笔/设 恒 4 面），
                // 不能再拿它压缩标题 —— 否则概览大卡标题永远是小字。改绑 facePanelOn
                // （只有面面板真满盖内容区时才让位）。
                // 2026-10-31 补：面面板打开时大标题压到 20px 单行（面板要吃内容区）。
                font.pixelSize: host.facePanelOn
                                ? Math.min(host.exTitlePx, 20) : host.exTitlePx
                font.weight: Font.Bold
                minimumPixelSize: host.th.fsTitleXs
                fontSizeMode: Text.Fit
                wrapMode: Text.WrapAnywhere
                maximumLineCount: host.facePanelOn ? 1 : 3
                elide: Text.ElideRight
            }

            // 展开态通知时间：贴标题**首行**基线（不是整个多行标题块的垂直中心，
            // 否则标题折成 3 行时时间会漂到中间，看着像副标题）。
            Text {
                id: exTime
                visible: host._showNoticeTime
                anchors.right: parent.right
                anchors.rightMargin: 48
                anchors.top: exTitle.top
                anchors.topMargin: 3
                text: host._noticeTime
                color: host.th.sub
                font.pixelSize: 11
            }

            // 描述：Markdown 分行（**粗** / # 标题 / - 列表 / \n）
            // 用 RichText 直接吃桥预渲染的 descHtml；多行、超宽自动回退省略。
            Text {
                id: exDesc
                anchors.left: exTitle.left
                anchors.right: exTitle.right
                anchors.top: exTitle.bottom
                anchors.topMargin: 6
                visible: !host._ftActive   // #198：传输中隐藏 stale 的 "0%" 描述，改由进度条呈现
                text: bridgeRef ? bridgeRef.descHtml : ""
                textFormat: Text.RichText
                color: host.th.sub
                // 2026-10-12 用户反馈「字数太少太小」：正文 13→15px，
                // 行数上限 5→10（原来长通知第 6 行起就被 … 吃掉）。
                font.pixelSize: host.th.fsBody + 2
                font.family: "Microsoft YaHei UI, PingFang SC, sans-serif"
                wrapMode: Text.WordWrap
                maximumLineCount: 10
                elide: Text.ElideRight
                lineHeight: 1.32
            }
}
