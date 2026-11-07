# automation 5e1e1866 · viewer 令牌层 Md3→Theme 迁移 · 执行记忆

> 大目标：Md3.qml 退役、UI 令牌单一真源（P4）。每轮小批 3-5 文件闭环。

## 轮次台账

| 轮 | 日期 | 文件数 | 处数 | 提交 | 备注 |
|---|---|---|---|---|---|
| 1 | 2026-10-30 | 5 | 183 | `ae5792f` | DesktopConsole/DashInsightCards/ExamMode/Sidebar/OobeConfig |
| 2 | 2026-10-30 | 60 | 674 | `4286b4b` | 全量收口（含 fr* 归一 + 暗色 binding target 切 Theme）；代码区 Md3 归零 |

## 关键经验（下轮必读）

1. **`import ".../components/theme"` 不能删**：该 import 同时暴露 `singleton Md3` 与 `singleton Theme`
   （qmldir 实证）。文件迁完后 `Theme` 仍需此 import。任务原步骤 3「删 import」不成立，各轮一律保留、只改注释。
2. **替换脚本跳过区必须原样 copy**：第一版误填空格，清空了 import 路径/emoji/字符串；已回滚重跑。
   跑完必做「字符串字面量集合 HEAD vs 新」对比，确保丢失 0。
3. **`fr*` 系（fresh 令牌）Theme 无对应**：frInk/frGreen/frLine/frCard/frRIn/frRCard/frShadow 等，
   集中在 fresh 组件与 class/* 页族。需先开专项定语义映射，不宜和其他页混批。
4. **字号归一**：按映射表字面量（bodyS12/bodyM14/titleS16/titleL20…），会改动 Md3 原值（headlineS24→16 等）。
   表外字号（labelS11、displayM45、body13 13、headlineL32、displayL57）保留原值。
5. **`Md3.dark`** 是 bool 非 token，映射到 `Theme.dark`。

## 验证基线（每轮同口径）
- 4a 结构门禁 0 新增违例 / 4b 构建 exit0 / 4c 探针 5文件 status===Ready / 4d 令牌差集 0 未定义。

## 进度
- 起始 64 文件 857 处 → 两轮后 **代码区 Md3. 残留 = 0**（60+5 文件，674+183 处）。
- 遗留：注释里的「Md3.*→Theme.*」迁移说明（无害）；`Md3.qml` 文件暂不能删（control-qt 仍消费）。
- 暗色模式：`Binding{target:Theme;property:"dark"}` 已落地（原本 Theme.dark 从未置位，必须切）。
- fr* 已归一：frGreen→success、frInk→textPrimary、frCard→surface、frRCard→radius.lg(18→14)、
  frShadow+alpha 组合→shadow.soft（FreshCard 手工）。
