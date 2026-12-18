import QtQuick 2.15
import "."

// 状态栏 · 收起态胶囊（通知/媒体播放条）；宿主传入 root 与 bridgeRef。
        Item {
            id: collapsedRow
            property var host: null
            property var bridgeRef: host ? host.bridgeRef : null
            function playIcon(name) { csIcon.play(name) }
            function stopIcon() { csIcon.stop() }
            visible: !host._expanded && !host._morphOn
            anchors.fill: parent

            MotionIconSlot {
                id: csIcon
                name: bridgeRef ? bridgeRef.icon : ""
                tint: host.th.fg
                px: 22
                anchors.left: parent.left
                anchors.leftMargin: 14
                // 组件1：岛面是媒体时整体上移，给底部时间行/进度条让位
                anchors.verticalCenter: parent.verticalCenter
                anchors.verticalCenterOffset: host.mediaIsContent ? -8 : 0
            }

            Text {
                id: csTitle
                anchors.left: csIcon.right
                anchors.leftMargin: 12
                // 2026-10-17「通知写上时间」：右上角让出时间的位置（时间本身贴鲸鱼左缘）。
                // 媒体态不显示时间 ⇒ 回落到原来的 42（给鲸鱼让位）。
                anchors.right: host._showNoticeTime ? csTime.left : parent.right
                anchors.rightMargin: host._showNoticeTime ? 6 : 42
                anchors.verticalCenter: parent.verticalCenter
                anchors.verticalCenterOffset: host.mediaIsContent ? -8 : 0
                // 组件1：岛面是媒体时字号降到 13（长曲名不截断）。
                // ⚠️ 不加「正在播放：」前缀：岛宽由 C++ 按内容定（收起态 ~200 起，
                //    geometryForContent），前缀 ~78px 会把曲名挤成省略号；
                //    "在播放"由音乐图标 + 进度条 + 时间文字表达，不缺这一句。
                text: bridgeRef ? bridgeRef.title : ""
                color: host.th.fg
                font.pixelSize: host.mediaIsContent ? 13 : host.th.fsTitle
                font.weight: Font.Bold
                elide: Text.ElideRight
            }

            // 通知时间：与标题同一基线，贴鲸鱼左缘（右侧 42 是鲸鱼的领地）。
            // 用 10px + sub 色：它是"辅助信息"，不能和标题抢视线。
            Text {
                id: csTime
                visible: host._showNoticeTime
                anchors.right: parent.right
                anchors.rightMargin: 46
                anchors.verticalCenter: csTitle.verticalCenter
                text: host._noticeTime
                color: host.th.sub
                // 2026-10-17：10px 在 332 胶囊里和鲸鱼糊成一片（实测截图），回到 11
                font.pixelSize: 11
            }

            // 渠道标签（2026-10-27 · F 收尾第 2 项）：落在**描述行首**，与描述同一行。
            // 为什么不放标题行：标题是主角，抢占宽度会把它压成省略号（岛宽由 C++ 按内容定）；
            // 描述行本来就有一条空位，"渠道 + 内容"读起来正是「课程提醒：数学 · 08:00」。
            // ⚠️ 媒体态不标（媒体不是通知，标了反而误读）；媒体态本来就占满这行。
            IslandChannelChip {
                id: csChannel
                visible: !host.mediaIsContent && host._channel !== ""
                th: host.th
                text: host._channel
                anchors.left: csTitle.left
                anchors.top: csTitle.bottom
                anchors.topMargin: 1
            }

            Text {
                // 2026-11-24：媒体态由下方 visible 统一裁决（见文件尾部 mediaIsContent 判断）
                // 有渠道标签时描述让位到标签右侧（6px）；无标签时逐字回到旧版式
                anchors.left: csChannel.visible ? csChannel.right : csTitle.left
                anchors.leftMargin: csChannel.visible ? 6 : 0
                anchors.right: parent.right
                anchors.rightMargin: 42
                anchors.top: csTitle.bottom
                anchors.topMargin: 1
                text: bridgeRef ? bridgeRef.desc : ""
                color: host.th.sub
                font.pixelSize: host.th.fsNote
                elide: Text.ElideRight
                // 2026-11-24：媒体态的描述行让位给进度条，状态统一走 mediaLeftText()。
                visible: text !== "" && !host.mediaIsContent
            }

            // ── 组件1：收起态媒体播放条（2026-10-15）────────────
            // 岛面是媒体时（mediaIsContent）补三样：底部 3px 进度条 / 已播-总长 /
            // 「点按展开互动」提示。图标+标题用上面 csIcon/csTitle 的 -8px 让位。
            // 提示用纯文字 —— ↑ 是符号字形，教室机字体不全会渲染成豆腐块。
            // 组件7（2026-10-15）四态：进度条与左下文案随 _mediaPhase 变 ——
            //   广播开始「即将播放」/ 播放中「已播 / 总长」/ 快结束「剩余 mm:ss」
            //   （进度条转琥珀）/ 播完「播放结束」（无进度条）/ 禁播（无进度条 +
            //   标题即提示语；图标由 C++ showIsland 给的 alert 驱动）。
            Item {
                id: mediaPlayBar
                visible: host.mediaIsContent
                anchors.fill: parent

                // 进度条（右缘停在鲸鱼左缘：鲸鱼占右下 ~36px）
                // 组件7：播完/禁播没有进度可画 ⇒ 整条撤下（留白交给左下文案）。
                Rectangle {
                    visible: !host._mediaNoProgress
                    anchors.left: parent.left
                    anchors.leftMargin: 14
                    anchors.right: parent.right
                    anchors.rightMargin: 40
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: 7
                    height: 3
                    radius: 1.5
                    color: host.th.light ? Qt.rgba(0, 0, 0, 0.10) : Qt.rgba(1, 1, 1, 0.14)
                    clip: true

                    Rectangle {
                        anchors.left: parent.left
                        anchors.top: parent.top
                        anchors.bottom: parent.bottom
                        width: host._mediaTotalMs > 0
                            ? Math.max(0, parent.width * Math.min(1, host._mediaElapsedMs / host._mediaTotalMs))
                            : 0
                        radius: 1.5
                        // 组件7：快结束 → 进度条转琥珀（"要完了"的预警）；其余走强调色。
                        // 2026-11-24：广播的面板强调色是近黑（被控端 neutralAccent），
                        // 深色胶囊上等于看不见 ⇒ 广播态改用前景色（白/黑随主题）。
                        color: host._mediaEnding ? host.mediaWarnColor()
                               : (host._bcContent ? host.th.fg : host.th.accent)
                    }
                }

                // 左下：四态文案（口径在 mediaLeftText()，展开态 mediaRow 共用）
                Text {
                    // ⚠️ 2026-10-15 组件7 顺带修复（探针日志实锤，非本次引入的改动）：
                    //    原写 `anchors.left: csTitle.left`，但本 Text 在 mediaPlayBar 内、
                    //    csTitle 在 collapsedRow 内 ⇒ 对它是"父的兄弟"，QML 报
                    //    "Cannot anchor to an item that isn't a parent or sibling" 并
                    //    **丢弃该锚**。改绝对值：csIcon.left(14) + 图标宽 22 +
                    //    csTitle 的 leftMargin(12) = 48（与 csTitle 左缘逐字对齐）。
                    anchors.left: parent.left
                    anchors.leftMargin: 48
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: 12
                    visible: text !== ""
                    text: host.mediaLeftText()
                    color: host._mediaEnding ? host.mediaWarnColor() : host.th.sub
                    font.pixelSize: 11
                }

                // 右下：展开互动提示
                // ⚠️ 宽度阈值：岛宽由 C++ 按内容定（~200 起），窄岛下本提示会与
                //    左下时间文字 x 重叠（实测 200 宽：时间 48..113 vs 提示 98..158）
                //    ⇒ 放不下就撤，保时间文字（进度条+图标已够表意）。
                // 组件7：快结束时改述"即将结束"；播完/禁播撤下（没得听）。
                Text {
                    anchors.right: parent.right
                    anchors.rightMargin: 42
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: 12
                    // 2026-11-24：展开态已删，「点按展开互动」是死提示（点一下只会收岛）。
                    //   只保留"快要结束了"这一条真提示。
                    text: "即将结束"
                    color: host.mediaWarnColor()
                    font.pixelSize: 10
                    visible: host._mediaEnding
                }
            }
        }
