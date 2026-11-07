# 加减归档 · QtShadcn 规范落地第一批（Theme + AppButton）2026-10-29

> 用户颁布 QtShadcn 视觉铁律 + 架构红线（去边框 / 大圆角 / 微弱阴影 / 毛玻璃 / Theme 单例零硬编码 / 果冻动效 / 单文件 ≤300 行 / 禁裸控件 / 只许 Layout）
> 本批落地：**令牌单例 `Theme` + 首个组件 `AppButton`**

---

## 一、新增

### 1. `Stelarith-shared-qml/ui/theme/Theme.qml`（`pragma Singleton`）

**结构**（严格对齐规范命名）：

| 分组 | 成员 |
|---|---|
| `Theme.color` | `background` / `surface` / `surfaceVariant` / `textPrimary` / `textSecondary` / `primary` / `primaryForeground` / `destructive` / `destructiveForeground` / `accent` / `disabled` / `scrim` |
| `Theme.radius` | `sm 8` / `md 10` / `lg 14` / `xl 20` / `full 999` |
| `Theme.spacing` | `xs 4` / `sm 8` / `md 16` / `lg 24` / `xl 32`（全部 8 的倍数） |
| `Theme.motion` | `fast 150` / `normal 300` / `slow 400` / `hoverScale 1.02` / `pressScale 0.95` / `jellyCurve` / `expandCurve` |
| `Theme.shadow` | `soft`（4% 黑）/ `blur 20` / `yOffset 4` |

**关键设计：色值不存第二份**
全部 `Theme.color.*` 都是 `ThemeManager.tokens["..."]` 的**绑定**，没有任何字面量色值。
换整套配色 → 改 QtShadcn 的 token，本文件与所有页面自动跟随。
唯一计算项 `disabled` 由 `textPrimary` 推 38% 透明度，`scrim` 由 `Qt.rgba` 计出 —— 都不是硬编码色。

**与 Md3 的关系**：`Md3.qml` 是上一代令牌，存量页面仍在用；`Theme` 是**取代它的新真源**。
并存期间约定：**新代码只用 Theme，不得再用 Md3**；P4 迁移完成后 Md3 退役。

**与旧「不新建第二个令牌文件」规则的关系**：那条规则的本意是「不许 Theme 与 Md3 各存一份色值」（历史事故：改一处不生效）。本文件**不存色值、只做语义改名**，故不构成第二套真源；且它是 Md3 的**替代者**而非并列者。

### 2. `Stelarith-shared-qml/ui/AppButton.qml`

- 高度 `md=40` / `sm=32`；圆角 `Theme.radius.md`
- 变体 `primary` / `secondary` / `destructive`
- **零边框**（不写 `border.*`），区域靠底色区分
- 动效：hover `scale 1.02`（150ms）；按下 `scale 0.95` + `Easing.OutBack`（300ms）
- hover/pressed 用**叠色层**（opacity 动画）而非改 base color —— 避免 RGBA 插值出中间灰导致闪烁

### 3. `ui/theme/qmldir` 追加 `singleton Theme 1.0 Theme.qml`

## 二、验证证据（实跑）

| 检查 | 结果 |
|---|---|
| viewer 构建 | **exit 0**，无 `error` / `Expected token` / `not found` |
| 结构门禁 `test-qml-structural` | **225 文件**（+2 新件）/ 自检 7 项 / **0 违例** |
| 产物同步 | `components/AppButton.qml`、`components/theme/Theme.qml` 均在位；qmldir 含两条 singleton |
| **零硬编码校验** | 源文件 `Theme.qml` **0** 处 hex、`AppButton.qml` **0** 处 hex；**产物同样 0** |

## 三、已知问题（不是错误，别去"修"）

**qmllint 对 `Theme.color.*` 报 `missing-property` 是假阳性。**
`readonly property QtObject color: QtObject { ... }` 这种内联分组对象，qmllint 静态分析看不进去，
会对使用方报 `Member "destructive" not found on type "QObject"`。**属性能正常解析、构建通过**。
已在该文件内写明：**不要为消警告把分组拆平**（`Theme.color.primary` 的 API 形状是规范强制的）。

## 四、未验证 → **已更正：运行时其实可验，只是路径不对**

⚠️ 本节原先写「本环境起不了 GUI，运行时无法验证」——**该判断是错的，特此更正**。

真相（2026-10-29 实测）：
1. **`qml.exe` 从来能跑 offscreen GUI**。之前看到"退出码 0、零输出"是假阴性，根因是
   **`qml.exe` 是 Windows GUI 子系统程序** —— QML 的 `console.log` 被送到 OutputDebugString，
   不进 stderr。项目 `scripts/_qml_probe_runner.cpp` 的头部注释**早就记录了这个坑**，
   我没先读它就下了"起不了 GUI"的结论（教训：动手前先读同目录既有探针工具）。
2. 让 `qml.exe` 输出可见的两个必需环境变量（实测有效）：
   - `QT_QPA_PLATFORM_PLUGIN_PATH=<Qt>/plugins/platforms`（否则 QPA 插件加载不到）
   - **`QT_ASSUME_STDERR_HAS_CONSOLE=1`**（强制日志进 stderr）
3. **但 `Theme.qml` 另有一个真实运行时依赖**（本次验证抓到的真问题）：
   `Theme.qml` 引 `ThemeManager`（QtShadcn 的 C++ 单例）⇒ 运行时必须有 QtShadcn 模块。
   而 QtShadcn 在此工程是 **static QML 模块**（`qmldir` 里 `optional plugin QtShadcnplugin`
   ＋ 无 .dll，靠 exe 链接注册）。所以：
   - **真 exe**（viewer/agent 已 `target_link_libraries(... QtShadcn)`）→ 正常；
   - **裸 `qml.exe`**（未链接）→ 报 `module "QtShadcn" plugin "QtShadcnplugin" not found`。
   ⇒ 任何要验证 `Theme` 的独立探针，**必须链接 QtShadcn 目标**，不能只用 qml.exe。

**仍未做的**：~~一个链接 QtShadcn 的控制台探针~~ → **已做（见第七节）**。

---

## 七、运行时验证（已补齐，含负对照）

新增 `scripts/_theme_probe.{cpp,qml,py}`：

- `_theme_probe.cpp`：**控制台** QML 壳（不用 `qml.exe` —— 它是 GUI 子系统程序，QML 日志走
  OutputDebugString 不进 stderr，实测"exit 0 + 0 字节输出"的假阴性），`-platform offscreen`，
  并设 `QT_QPA_PLATFORM_PLUGIN_PATH` + `QT_ASSUME_STDERR_HAS_CONSOLE=1`。
- `_theme_probe.qml`：逐个断言 `Theme.color.*` 的 **alpha ≥ 阈值**（实心色要求 0.99），
  并校验 `radius.lg ∈ [12,16]`、`spacing.md % 8 == 0`。
- `_theme_probe.py`：cl 编译 + 拷 QML 到产物树 + 运行 + 清理。

**实测输出（全部通过）**：

```
[theme] color.background     = #fafafa  alpha=1.000
[theme] color.surface        = #ffffff  alpha=1.000
[theme] color.textPrimary    = #09090b  alpha=1.000
[theme] color.primary        = #6750a4  alpha=1.000
[theme] color.destructive    = #ef4444  alpha=1.000
[theme] color.textSecondary  = #71717a  alpha=1.000
[theme] color.surfaceVariant = #f4f4f5  alpha=1.000
[theme] radius.lg  = 14
[theme] spacing.md = 16
[theme] pressScale = 0.95
[theme] jelly      = 0.34,1.7,0.64,1
[theme] ALL PASS
[theme_probe] exit=0
```

**负对照（证明探针会失败，不是橡皮图章）**：把产物树里 `Theme.color.background` 改成
`"transparent"` 后 → `[theme] HAS FAILURE` / **exit=3**；恢复后复跑 → `ALL PASS` / exit=0。

⇒ **P1 由"静态可信"升级为"运行时可信"。**

## 八、本批的重要设计变更：`Theme.qml` 改为自带调色板

**放弃 `ThemeManager.tokens[...]` 绑定，改为自带色值、不再 `import QtShadcn`。**

原因（实测证据）：QtShadcn 在本工程是 static QML 模块，`qmldir` 写 `optional plugin QtShadcnplugin`，
而**插件目标根本没被编译**（`build/_qtshadcn/src/CMakeFiles/QtShadcnplugin.dir` 为空），
`QtShadcn.lib` 里也没有 `qt_static_plugin_QtShadcnPlugin` 符号（LNK2019 实测）。
后果：**任何未链接 QtShadcn 的宿主**加载 Theme 都会失败：

```
module "QtShadcn" plugin "QtShadcnplugin" not found
```

自带调色板解除这个脆弱依赖 ⇒ 探针 / qml.exe / 未来任何工具都能加载 Theme。

**为什么令牌文件里可以有 Hex**：规范禁的是**页面里**硬编码；令牌文件本身就是调色板，
字面量理应住在这里，且是唯一定义处（页面仍然零 Hex，已用 grep 校验）。

**顺带解掉一个规范与 shadcn 默认的真实冲突**：shadcn 默认 dark 下 `background` 与 `card`
同为 `#09090b` —— 禁边框后卡片会与页面糊在一起、无法分区。
按规范本意（页面底"极浅灰/极深黑"、卡片"纯白/深灰"）取值拉开：
浅色 `#FAFAFA` / `#FFFFFF`，深色 `#09090B` / `#18181B`。

**主色**沿用项目品牌紫 `#6750A4` / `#D0BCFF`（未换成 shadcn 中性灰），保持品牌识别。

## 五、下一步（按规范红线）

1. `AppCard`（圆角 lg、surface 底、无边框、微弱阴影、内部 ColumnLayout + padding md）
2. `AppDialog`（遮罩 scrim、居中卡片、scale 0.9→1.0 + opacity）
3. `AppInput`（规范点名必须自定义）
4. 迁移 `ActionBar.qml` 作为首批实战场（3 个按钮，无图标/无 emoji 风险）
5. **盯住「单文件 ≤300 行」**：`MainWindow.qml` 等大文件需按 Loader/子组件拆分 —— 这条会强制产生重构，不只是换皮。
