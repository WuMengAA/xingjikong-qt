// TKCode.Arc → Qt/QML 移植验收契约（v1，用户点单「100% 完全一致，保持原味」）
//
// 适用范围：Stelarith-shared-qml/arc/ 下所有从上游 TKCode.Arc 移植的组件。
// 上游钉死：https://github.com/AIDotNet/TKCode.Arc commit 695a85d727772490c03ff6586455796d6f4af16f
// （git describe v1.1.0-6-g695a85d7，MIT）。改动上游版本必须先改本文件的 commit 并逐项重验。
//
// 本契约不替 README.md §0「本包是按真源码真值重写的 QML/JS 实现，不是上游 C# 代码拷贝」翻案：
// QML 栈无法逐字复刻 C# 的 class/partial/RelayCommand/DataTemplate。用户口径「100% 完全一致」在本包落地为
// **可逐项验真的视觉/令牌/行为真值一致**；凡下游 QML 与上游 C# 表达形式不同之处，以「真值一致、形态不同」
// 记账，禁止写成「我觉得更好」的改良。

## 一、六条验收项（全过才算一个组件移植完）

### C1 来源可溯源（出处逐字）
每个新件必须在本文件「移植台账」附一行，给出：
- 上游源文件路径（如 `src/TKCode.Arc/Toggles/Rating/RatingStars.cs`）与 commit 内的 blob 前缀或 GitHub raw URL；
- 上游令牌/几何/文本的来源文件与行号（如 `tests/Baselines/tokens/light-default.json` 的键路径）；
- 取不到源文件 → 不得移植；README §0.4 的 upstream 仓库是可访问的（raw.githubusercontent.com 200 实测），
  所以「拿不到」必须写明失败 URL 与状态码，不许用想象补。

### C2 令牌零硬编码（数值等于上游真值）
- 颜色/字号/圆角/间距/动效时长一律 `th.design()` / `th.ct()` / `th.n()` / `th.dur()` / `th.springSettle()`，
  与 README §0.6 一致；新增 token 必须来自上游基线 JSON 或控件 cs 常量，附行号。
- `th.ct()` 键必须是静态字面量（README §0.6 / lab issue 2/7），禁止动态拼接。
- 兜底值（th 为 null 时的 ternary）必须等于令牌浅色真值；确无浅色基线时留空并写原因，不许「顺手调好看」。
- 验收：静态 grep 新增件零裸 `#RRGGBB` / 裸 px 尺寸（注释/兜底除外）；逐项对照上游常量表打勾。

### C3 几何/排版逐值一致
- 控件的行列数、间距、对齐、裁剪区、圆角、尺寸档位（如 Rating 的 CellSize MD36/SM28/LG44、
  GlyphSize 24/18/30、CellGap 2、CellRadius 12）逐值对照上游源码或基线，台账写「上游值 → QML 表达式」。
- 部分填充、截断、可见性阈值等算法照抄上游逻辑（如 RatingStars.cs 的
  `Portion(value,index) => Math.Clamp(value-index,0,1)` → `Math.max(0, Math.min(1, _shown-i))`），
  不得改成自创的 ease/round/插值。

### C4 文案逐字一致
- 英文默认文案照抄上游原文（含大小写、空格、标点）；中文文案若上游有官方中文则照抄，
  若上游无中文则保留英文并 `qsTr()`，不写「更顺口」的本地化改写。
- 新增文案台账写「上游字符串 → QML 字符串」。

### C5 交互/状态语义一致
- 属性名对齐官方 PascalCase 的 camelCase 形态（如 IsEnabled→enabled、SelectionChanged→onSelectionChanged），
  不自造新名；事件触发条件（点击区域、hover、键盘、禁用态不响应）与上游一致。
- 状态机逐项对照：上游有几个状态、各状态转移条件，QML 必须一一对应；不得删减「用不上」的状态。
- 验证：离屏探针逐状态实例化 + 断言（复用 scripts/_arc_*.py / _arc_*.cpp 模板），并做**一次反向验证**：
  把某个真值故意改错，探针必须红；改回恢复绿。

### C6 跑得到 + 可比对
- `.qml` ≤ 200 行（AGENTS.md §10.5）；新增后跑 `node tools/gen_qmldir.mjs .` 重登记 qmldir；
- `node Stelarith-shared-qml/scripts/test-ui-terms.mjs` 文案门禁过；
- `qml -I <父目录> Demo.qml` 或 C++ 离屏 QQuickView 真跑截图，肉眼对照上游文档/演示的对应区块；
  日志无错不等于界面在。截图存 build/_arc_port_shot/ 并被 .gitignore 忽略，不入库。

## 二、禁止清单（违反即回滚，不讨论）
1. 禁止「我觉得这里上游设计不好，顺手改一下」——包括把方形改圆角、把 0.3 透明度改成 0.5、
   把英文文案改成中文意译、把 5 档改成 4 档。
2. 禁止把星集控业务语义（设备/班级/考试/监控）塞进移植件；arc/ 保持独立包，宿主注入数据/文案。
3. 禁止从 1.2.0 或任何非钉死 commit 取真值混进本包；要升版本先改本契约的 commit 并整包重验。
4. 禁止没有上游源文件就凭标题/视频画面/AI 想象补控件；视频只作索引，真值只认上游源文件与基线 JSON。
5. 禁止以「QML 表达不了」为由删功能；确实表达不了（如 C# partial class / RelayCommand）→ 在台账写
   「形态不可移植：xxx，行为等价实现：yyy」，并列出行为对照，不能静默丢弃。

## 三、判定口径（把「100%」说清楚）
- **做到 100% 的**：令牌数值、几何数值、字符串原文、状态转移条件、可见性/禁用/裁剪语义、许可归属。
  这些逐项可验真，任一不符就是 fail。
- **做不到逐字的**：C# 语言机制（partial class、泛型、DataTemplate、RelayCommand 命名）与 Avalonia XAML 标记。
  这些按需转成 QML 对应形态，在台账记「真值一致/形态不同」，不冒充逐字一致。
- 两者合起来才叫用户口径的「完全一致、保持原味」；把「形态不同」伪装成「逐字一致」是造假，直接回滚。

### 3.1 取证红线（2026-11-19 实测补充）
- 本包 README §0.4 钉的 commit `695a85d727772490c03ff6586455796d6f4af16f` 在 GitHub API 上返回 **404**：
  `https://api.github.com/repos/AIDotNet/TKCode.Arc` → 404；
  `.../git/trees/695a85d...?recursive=1` → 404；
  `https://codeload.github.com/AIDotNet/TKCode.Arc/tar.gz/695a85d...` → 404。
  仅 raw 域 `https://raw.githubusercontent.com/AIDotNet/TKCode.Arc/695a85d.../README.md` 实测 200。
- 结论：**公开 GitHub API 已拿不到该 commit 的源树清单**，因此 C1「来源可溯源」对任何新件都必须
  逐文件给出 raw.githubusercontent.com 的 200 URL 与逐字内容；**拿不到单个源文件 = 不移植**。
- 本轮 15 个 GAP 组件（TreeSelect/FormItem/OnScreenKeyboard/WindRose/Sankey/Sunburst/RaceBar/
  Gantt/PlanComparison/AiChat/AgentOrchestrator/ModelTraining/GlassTabBar/MagnifyDock/SandText）
  的源路径尚未逐文件取证；在 C1 完成前不得凭视频标题/官方简介/记忆造 QML。
- 现有 132 个 QML 已入库（README §0.4 令牌源与源码路径已记），本次先**复核既有件的真值**，
  不急扩新件——新件无源可溯就是造假。

## 四、移植台账（每完成/在做一个组件填一行；未填视为未完成）
| 组件 | 上游源文件(commit 内路径) | 关键真值(值→QML 表达式) | 文案对照 | 状态对照 | 验证(探针/截图/反向) | 结论 |
|---|---|---|---|---|---|---|
| ArcRating（既有件，复核中） | src/TKCode.Arc/Toggles/Rating/RatingStars.cs | CellSize MD36/SM28/LG44；GlyphSize 24/18/30；CellGap 2；CellRadius 12；KeptOpacity 0.3；Portion=Math.Clamp(v-i,0,1) | 待逐字核对 | 待核对 | 待补探针 | 待复核 |
| ArcGliding（既有件，复核中） | Core/Primitives/GlidingIndicator.cs | Spring=Snappy；settle 时长 + Enter 贝塞尔 | — | 待核对 | 待补探针 | 待复核 |
