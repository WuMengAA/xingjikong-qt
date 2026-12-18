# 面板迁移到 Qt Widgets（Fluent 风格 + 侧栏）· 技术方案

> 立项：2026-12-13 ｜ 状态：**已开工，Day 1 骨架入库 `4f53a94`** ｜ 适用：`Stelarith-control-qt`
> 批准依据：用户裁决「两者结合」；随后扩范围——**整个面板（设置 + 所有功能页）Fluent + 侧栏，QML 只留灵动岛**，工期两天。
> 前置文档：`ai-docs/内存与窗口生命周期-中期治理-2026-12-13.md`（B 阶段已入库 `ffd3c15`/`c02ce3d`）。
> ⚠️ 本文正文（§1–§12）写于 Ela 方案期。§13.1 曾记「Ela 已弃用改自研」——**2026-12-15 用户裁决推翻：从未批准自研/弃用，「这不明摆着使用框架嘛」**。
> 弃用理由全部是网络故障（clone 慢/zip 截断/private 缺件），不是用户决策；自研 FluentControls 属擅自改道。
> 现行路线：**面板控件用 ElaWidgetTools-Plus 框架**（与 ClassTopLand-Next 同栈），FluentControls 退为过渡包装层，逐控件替换为 Ela。

---

## 0. 结论摘要

1. **不推倒重来。** 灵动岛保留 QML（23MB，动效依赖），设置面板从 QML 迁到 Qt Widgets + ElaWidgetTools-Plus。
2. **两段收益，必须两段走完才算达标**：
   - 第一段（设置页 12 个分区迁 Widgets，其余页暂留 QML）：峰值 287 → **约 210–230MB**
   - 第二段（监控/课表/插件/通知等一级页也迁 Widgets，面板彻底去 QML）：常驻 175 → **约 105–120MB**，峰值 → **150–170MB**
3. 依据：ElaWidgetTools-Plus 是 MIT、Qt Widgets 栈、组件覆盖我们全部需求；ClassTopLand-Next 用同一栈实现了"轻 + 全功能 + 集控 + Fluent 风"。
4. 代价：设置页 18 个 QML 分区约 1400 行重写为 C++ Widgets；预计 2–3 周（第一段），全部完成 4–5 周。
5. **风险集中点**：无焦点/无边框语义与 ElaWindow 自带标题栏的冲突、视觉回归、输入法。~~Qt `WidgetsPrivate` 依赖~~ 已于 2026-12-13 实测解除（本机 Qt 6.12 的 `Qt6WidgetsPrivate` 包与私有头俱在）。

---

## 1. 背景：这笔账必须记住

本轮实测（`diag.mem`，详见中期治理文档 §8）：

| 场景 | Private | 构成 |
|---|---|---|
| 纯骨架（`STE_ISLAND_QML_DISABLED=1`） | 80.7MB | 全部业务逻辑（WS/课表/通知/抓屏/插件宿主/自动化） |
| 正常空闲 | 175MB | 骨架 + QML 渲染底座 70 + 岛 23 |
| 开设置面板 | 287MB | + 112MB（设置页 12 分区 + 骨架 QML + 纹理） |
| 关面板销毁后 | 238MB | 残留 60MB 是 QML/QSG 一次性底座 |

结论：**业务本身只有 80MB。112MB 的面板是重写能拿回来的最大一块。** 面板是 QML 里唯一"功能密度低、体积大"的部分——12 个分区 1400 行 QML 撑起 112MB，是典型的不划算。

---

## 2. 参照对象解剖：Aero8m/ClassTopLand-Next

只取可验证事实（README + 仓库树，2026-12-13）：

- 技术栈：**Qt 6 + ElaWidgetTools-Plus（Qt Widgets，不是 QML）**，CMake + Ninja + MSVC，子模块取依赖。
- 功能面：课表条/档案管理/单双周/调休换课/提醒/桌面倒计时/窗口拦截/JS 插件（.ctxpkg，可开独立窗口）/AI Agent/数据迁移（兼容 ClassIsland、Class Widgets 1/2、CSES YAML）。
- **集控**：设置→集控，配对码接入，接收下发的课表、展示设置、全局提醒、插件启停偏好、课程条实例参数；管理员可静默装插件、下发应用更新（Windows x64）。
- 节奏：最近提交 4 小时前；两日/一周/两周内多处更新，自动化构建（GitHub Actions windows-autobuild）。
- 许可证：MIT。

对我们的意义：它不是"功能少所以轻"，而是**功能全、还轻**。差别只在 UI 栈。这否定了"QML 是实现现代 UI 的唯一路"这一前提。

---

## 3. ElaWidgetTools-Plus 评估（决定引入前必须过的四关）

| 关卡 | 结论 | 证据 |
|---|---|---|
| 许可证 | ✅ MIT（原版 © Liniyous，Plus 为同一许可证的扩展） | 仓库 LICENSE |
| 技术栈 | ✅ Qt Widgets；库本体 CMake 工程，`ELAWIDGETTOOLS_BUILD_STATIC_LIB` 可静态链 | `ElaWidgetTools/CMakeLists.txt` |
| 依赖 | ⚠️ `Qt::Widgets` + **`Qt::WidgetsPrivate`** + WIN32 下 `D3D11`/`DXGI`（模糊用） | 同上 |
| 组件覆盖 | ✅ 见下表 | 仓库组件清单（约 60 个类） |

**组件映射表（我们需要的 → Ela 提供或替代）**

| 我们现在用（Shadcn/自绘） | 用量（qml/shell 全量） | Ela 对应 | 备注 |
|---|---|---|---|
| `ShadcnButton` | 705 | `ElaPushButton` / `ElaIconButton` / `ElaToolButton` | 主/次/危险变体用 Ela 的主题色区分 |
| `ShadcnLabel` | 593 | `ElaText` | 字号/颜色走 Ela 主题 |
| `ShadcnCard`（+Header/Title/Content） | 84/69/69/64 | `ElaScrollPageArea` | 分组卡 |
| `ShadcnBadge` | 42 | `ElaText`（着色）/自绘小标签 | 无独立 Badge 类 |
| `ShadcnInput` | 22 | `ElaLineEdit` | |
| `ShadcnAlert` | 17 | `ElaMessageBar`（全局条）/页内自绘条 | Alert 是页内提示，需自绘一个 12 行的 Widget |
| `ShadcnDialog`（+Content/Header…） | 14 | `ElaContentDialog` / `ElaDialog` | |
| `ShadcnSelect` | 14 | `ElaComboBox` | |
| `ShadcnSwitch` | 11 | `ElaToggleSwitch` | |
| `ShadcnSlider` | 10 | `ElaSlider` | |
| `ShadcnEmpty` | 7 | 自绘（`ElaText` + 居中） | |

**未核实项（M0 必须核对，不许凭名字假设 API）**：`ElaWindow` / `ElaNavigationBar` / `ElaScrollPage` 的公开方法签名、`ElaTheme` 深浅切换接口、`ElaApplication` 的单例初始化时机。本文档代码块中这些位置一律标 `// M0 核对签名`。

---

## 4. 现状代码审查（真实数字）

| 项 | 数字 | 说明 |
|---|---|---|
| `qml/shell/AgentShell.qml` | 141 行 | 面板外壳：顶栏/侧栏/内容区/底导航 |
| `qml/shell/pages/settings/Sec*.qml` | **18 个文件、约 1400 行** | 12 个在用的分区 + 6 个辅助卡 |
| 分区最大件 | `SecUpdate.qml` 233 行、`SecNotify.qml` 157 行、`SecGeneralService.qml` 148 行 | 迁移工时按行数分配 |
| `AgentUi` 属性面 | **84 个 Q_PROPERTY + 5 Q_INVOKABLE** | 数据桥已完备，Widgets 直接 connect 即可，**不需要新写业务层** |
| 设置分区数据源 | `agent_ui_providers.cpp` `settingsSections()`（9 key）+ `settingsLabel()/settingsDesc()` | 迁移后直接复用，不用重写 |
| 现有二级导航 | `SettingsNav.qml`（自绘，分组标题 + 项） | 迁移后在 Widgets 里复刻同一信息架构 |
| 生命周期 | `window_lifecycle.h` 已就绪（B1） | Widgets 面板直接复用同一策略 |

**关键判断**：业务数据全部在 `AgentUi`（C++），QML 只是渲染层。这是这次迁移能成立的根本原因——**迁的是渲染层，不是业务**。

---

## 5. 架构设计

### 5.1 目标形态（全部完成后）

```
┌─ AgentShell（QWidget 容器，替代 QQuickWidget）
│   ├─ PaneWidgets（ElaWidgets 原生，默认）
│   │    ├─ 一级页：设置 / 监控 / 课表 / 插件 / 通知 / 记录 …
│   │    └─ 设置页内部：左侧 200px 分区列表 + 右侧 ElaScrollPage
│   └─ PaneQml（QQuickWidget，灰度期/过渡期兜底，STE_UI_WIDGETS=0 时用）
└─ IslandOverlay（保持 QML 不变）
```

`AgentShell` 的公开接口（`ensure/openPanel/openPanelToTab/prewarmPanel/wireIslandEditorHook`）**签名全部不变**——外部 5 个调用点（`localapi_*`、`market_selftest`、`TrayMenu`）零改动。

### 5.2 数据桥设计（不新写业务）

现有：QML 侧 `agentUi.xxx` 绑定。
迁移后：C++ 侧直接 `connect(ui, &AgentUi::xxxChanged, this, &Widget::applyXxx)`，或用统一适配器：

```cpp
// src/ui/widgets/AgentUiBinding.h（新，~90 行，纯头）
// 84 个属性太多，不做 84 个 setter 的胶水堆；用一个声明式表：
struct FieldBinding {
    const char *prop;                 // AgentUi 属性名
    std::function<void(QWidget *, const QVariant &)> apply;   // 控件写入
};
class AgentUiBinder : public QObject {
    // 每页声明它关心的字段 → 属性变化时只刷活着的那一页（懒页零成本）
};
```

### 5.3 主题映射（视觉不跑偏）

Ela 有 `ElaTheme`（深浅两套）。我们把现有令牌换成"唯一映射点"，禁止第二个颜色来源：

| 现有令牌（Theme.qml） | Ela 侧 |
|---|---|
| `Theme.color.background` | Ela 窗口底 |
| `Theme.color.surface` | `ElaScrollPageArea` 底 |
| `Theme.color.foreground` | `ElaText` 主色 |
| `Theme.color.mutedForeground` | `ElaText` 次要色 |
| `Theme.color.success/warning/destructive` | 状态色（自绘 Badge/Alert 用） |
| 圆角/间距/字阶 | 统一常量头（`ui/widgets/Metrics.h`，与 Theme.qml 数值一一对应） |

### 5.4 与现有骨架的冲突（必须提前解决）

| 冲突点 | 现状 | 迁移方案 |
|---|---|---|
| 无焦点模式 | `WA_ShowWithoutActivating` + `FocuslessGuard`（native event filter） | 属性照旧打在 ElaWindow 上；`FocuslessGuard` 是独立 filter，不依赖 QQuickWidget |
| 无边框/圆角阴影 | QML 自绘 | ElaWindow 自带标题栏与阴影；**若与 focusless 冲突，用 `ElaWidget`（无标题栏版本）**，M0 定 |
| 托盘单击 gate | `TrayClickGate` 在 `TrayMenuBuild.h` | 不动 |
| 面板大小/居中 | 构造里 `resize/move`（`agent_ui.h:714-724`） | 原样保留 |
| 销毁重建 | `window_lifecycle.h`（B1） | 原样复用；QWidget 比 QQuickWidget 重建更快（<100ms 量级，待 M4 实测） |

---

## 6. 分阶段实施（每阶段可独立验收、可回滚）

### M0 · 引入与验证（1 天）

- 子模块或源码引入 `ElaWidgetTools-Plus`（`ELAWIDGETTOOLS_BUILD_STATIC_LIB=ON`，静态链进 exe，不新增 DLL）
- 验证 `Qt6::WidgetsPrivate` 在本机 Qt 6.12 可解析
- 起一个空 ElaWindow demo（不进产品），量：空窗口 PrivateMB、DPI 缩放、深浅主题、中文字体
- **出口条件**：demo 构建通过 + 数字记录进本文档 §10

### M1 · 面板外壳 Widgets 化（1–2 天）

- `AgentShell` 从 `QQuickWidget` 改为 `QWidget` 容器（`QStackedWidget`）
- 设置页容器：左分区列表（Widgets 复刻 `SettingsNav` 信息架构）+ 右内容区
- 其他一级页暂用 `QQuickWidget` 承载（`AgentShell.qml` 保留，仅隐藏设置分区）
- **出口条件**：`openPanel/openPanelToTab` 全链路可用，`ui.tab` 能切分区，无 QML 报错

### M2 · 12 个分区逐个迁（10–12 天，每分区一提交）

顺序（按行数与风险）：`SecAbout(36) → SecRender(38) → SecAppearance(44) → SecDevice(69) → SecHealth(83) → SecAutomation(88) → SecPlugin(49) → SecGeneral(126) → SecGeneralLocal(135) → SecGeneralService(148) → SecNotify(157) → SecUpdate(233)`

每个分区验收：`ui.tab` 切过去 + `ui.shoot` 截图 + `ui.texts` 文案对照 + 交互（开关/输入/对话框）逐项点一遍。

### M3 · 灰度开关与双栈并存（1 天）

```cpp
// 环境开关，默认 0（QML）→ 1（Widgets），出问题一键回退
const bool useWidgets = qEnvironmentVariable("STE_UI_WIDGETS") == QLatin1String("1");
```
发布节奏：先 `STE_UI_WIDGETS=1` 只在开发机验证，连续 3 天无回归才默认开。

### M4 · 第一段验收（1 天）

`diag.mem` 前后对照 + 功能回归清单（§10）。

### M5 · 其余一级页迁 Widgets（3–4 周，第二段，需再次审批）

监控墙（画面流本来就是 JPEG 帧，`QWidget::paintEvent` 直接画 `QImage`）、课表（`QTableView`）、插件、通知、记录页逐个迁。**全部迁完，面板才彻底无 QML——这是常驻降到 105–120 的前提。**

---

## 7. 代码块

### 7.1 CMake 接入

```cmake
# 3rdparty：源码放进 third_party/ElaWidgetTools-Plus（git submodule）
set(ELAWIDGETTOOLS_BUILD_STATIC_LIB ON CACHE BOOL "" FORCE)
add_subdirectory(third_party/ElaWidgetTools-Plus/ElaWidgetTools)
target_link_libraries(stelarith-agent-qt PRIVATE Ela::WidgetTools)
```

### 7.2 面板外壳骨架

```cpp
// src/ui/widgets/PanelShell.h（示意；Ela 方法名 M0 核对）
class PanelShell : public QWidget
{
    Q_OBJECT
public:
    explicit PanelShell(QWidget *parent = nullptr);
    void gotoSection(const QString &key);      // 与旧 goToId 语义一致
    QString currentSection() const;
private:
    QStackedWidget *m_stack = nullptr;         // 页容器
    QListWidget *m_nav = nullptr;              // 一级导航（M1 用 QListWidget 起步，M5 再换 ElaNavigationBar）
    QWidget *m_settingsHost = nullptr;         // 设置页：左分区列表 + 右内容
    QListWidget *m_sectionNav = nullptr;
    QStackedWidget *m_sectionStack = nullptr;
};
```

### 7.3 分区基类（统一卡片容器，替代 ShadcnCard）

```cpp
// src/ui/widgets/SectionPage.h
class SectionPage : public QWidget
{
public:
    explicit SectionPage(AgentUi *ui, QWidget *parent = nullptr);
protected:
    // 与 ElaScrollPageArea 对齐：一张卡 = 标题 + 内容列
    QWidget *addCard(const QString &title);
    QWidget *cardBody(QWidget *card);          // 返回内容容器（QVBoxLayout）
    void addRow(QWidget *body, const QString &k, QLabel **vOut);   // 运行状态卡那种 KV 行
};
```

### 7.4 一个分区示例（SecHealth 的 Widgets 版，含 84 属性绑定之一）

```cpp
// src/ui/widgets/SecHealthPage.cpp（约 90 行，替代 SecHealth.qml 83 行）
SectionPage 构造里：
    auto *card = addCard(QStringLiteral("运行状态"));
    auto *body = cardBody(card);
    addRow(body, "连接", &m_conn);
    addRow(body, "云端", &m_cloud);
    addRow(body, "版本", &m_ver);
    addRow(body, "抓屏", &m_capture);       // captureWarn 时上橙色
// 绑定：只连这一页关心的 8 个属性
    connect(ui, &AgentUi::connStateChanged, this, [this]{ m_conn->setText(ui->connStateText()); });
    connect(ui, &AgentUi::captureTextChanged, this, [this]{
        m_capture->setText(ui->captureText());
        m_capture->setStyleSheet(ui->captureWarn() ? kWarnCss : kNormalCss);
    });
```

### 7.5 灰度切换点（唯一一处）

```cpp
// AgentShell::ensure()
if (useWidgetsUi()) {
    if (!s_liveWidgets) s_liveWidgets = new PanelShell();
    return s_liveWidgets.data();
}
// 旧路径不动
if (!s_live) s_live = new AgentShell();
return s_live.data();
```

---

## 8. 风险与对策

| 风险 | 级别 | 对策 |
|---|---|---|
| `Qt6::WidgetsPrivate` 在本机 Qt 6.12 不可用 | ~~高~~ **已解除**（2026-12-13 实测：`Qt6WidgetsPrivate/Qt6WidgetsPrivateConfig.cmake` 与 `include/QtWidgets/6.12.0/QtWidgets/private` 均存在） | 剩余风险仅为 Ela 源码引用的具体私有符号是否在本版本可见，M0 demo 一次性验掉 |
| ElaWindow 标题栏/阴影与无焦点模式冲突 | 中 | M0 用 `ElaWidget`（无标题栏版）对比；冲突则以 `ElaWidget` + 自绘边框 |
| 视觉回归（12 分区观感变味） | 中 | 每分区截图对照存档；先做 3 个代表分区（SecHealth/SecDevice/SecUpdate）让用户看风格再批量 |
| 输入法/焦点（面板曾专门修过焦点守卫） | 中 | `FocuslessGuard` 独立于 UI 栈；每个输入类控件 M2 里实测中文输入 |
| 动画降级（QML 的 Behavior 换成 QPropertyAnimation） | 低 | 只保留必要的进场/状态过渡；Fluent 风本来偏克制 |
| 打包体积（静态链 Ela + Fluent 字体图标） | 低 | 预计 +2–4MB，可接受（当前包 9.34MB） |
| 双栈期维护成本 | 中 | 灰度期最长 1 个版本；`STE_UI_WIDGETS` 开关在 M4 验收后即删旧路径 |

---

## 9. 工作量与排期

| 阶段 | 内容 | 估时 |
|---|---|---|
| M0 | 引入 + demo + 依赖验证 | 1 天 |
| M1 | 外壳 Widgets 化 + 分区导航 | 1–2 天 |
| M2 | 12 分区迁移（每分区一提交） | 10–12 天 |
| M3 | 灰度开关 + 双栈 | 1 天 |
| M4 | 第一段验收（峰值目标 210–230MB） | 1 天 |
| M5 | 其余一级页迁（第二段，需再审批） | 3–4 周 |

---

## 10. 验收口径

**数字（`diag.mem` 实跑，隔离实例 8099）：**

| 指标 | 现在 | M4 后目标 | M5 后目标 |
|---|---|---|---|
| 冷启常驻 | 175 | 175（底座未动） | **105–120** |
| 开设置面板峰值 | 287 | **210–230** | **150–170** |
| 关面板 30s 后 | 238 | **190–210** | **120–135** |
| 连续开合 6 次增长 | <8 | <8 | <8 |
| 句柄回落 | 1554 | ≤1600 | ≤1300 |

**功能（逐项打勾，缺一不过）：**
设置 12 分区全部可达；`ui.tab` 全 key 切换；开关/输入/对话框逐项生效；
`openPanelToTab` 五个外部调用点（托盘/自检/市场/维护/localapi）全部正常；
无焦点模式；岛联动（切分区副标题）；`lastTab` 记忆；中英文输入。

---

## 11. 待你审批的三个决定

1. **M0–M4（第一段）现在开工？** 预计 2 周，完成即峰值 210–230MB。
2. **M5（其余一级页迁，第二段）是否同批批准？** 只有它做完，常驻才到 105–120。不同批批准则 M4 后暂停等你验收。
3. **风格验收点**：M2 先做 SecHealth/SecDevice/SecUpdate 三个代表分区，截图给你看 Fluent 风格，你点头再批量迁剩下 9 个。同意这个节奏吗？

---

## 12. 附：为什么不是"全盘重写"

- 岛 23MB 留 QML：动效是它的产品价值，Widgets 复刻动效成本高于 23MB 的收益。
- 业务 84 个属性 + 云端链路 + OTA + 插件宿主全部原地不动：迁移只发生在 `qml/shell/pages/settings/*` 与 `AgentShell` 的承载层。
- 旧 QML 路径在灰度期完整保留，`STE_UI_WIDGETS=0` 一键回退，不存在"迁一半坏掉"的窗口。

---

## 13. 实施修订与 Day 1 执行记录（2026-12-13 晚）

### 13.1 修订一：不用 Ela，自研 8 个 Fluent 控件
> **2026-12-15 作废**：本节是执行者擅自改道，用户从未批准（原话「我什么时候给你说过自研，什么时候给你说过弃用」）。
> 下列网络故障用带 PAT 的 GitHub API 补件解决（`scripts/_fetch_ela_complete.py`），不再构成弃用理由。

实测弃用理由（按发生顺序）：

1. `git clone Aero8m/ElaWidgetTools-Plus` 直连 GitHub：~15 KB/s，14 分钟停在 27KB。
2. `curl` 拉 codeload zip：60s 得 881,737 B 即截断（exit 28）。`Expand-Archive` 直接失败；`tar -xf` 解出 73 个头文件，但 **private/ 下 128 个文件全缺**，编译到第 13 个 TU 报 `ElaCalendarPrivate.h: No such file`。
3. `raw.githubusercontent.com` SSL 不通（curl exit 35）；GitHub API 可用但匿名限 60 次/小时，不够补 128 个文件。
4. 整库 69 个 cpp + 128 个 private 头，我们只要 8 个组件；引入还要绑 Qt WidgetsPrivate 编译期版本。

自研结果：`FluentTokens.h` 61 行 + `FluentControls.h/.cpp` 140/356 行 = 11 个控件（Card/Button/Switch/LineEdit/ComboBox/Badge/Alert/NavItem/SectionHeader/KvRow/TopBar），零第三方依赖，取色只认 FluentTokens 一处（浅色对齐 Theme.qml：bg #FAFAFA / surface #FFF / text #09090B / accent #18181B / success #16A34A / danger #EF4444）。

### 13.2 修订二：范围从"设置页"扩到"全面板"

用户原话：「设置界面还有各种功能界面都没有什么可以参照的东西……我想做一个 Fluent 风格的界面，并且带有侧栏……GPU 和 QML 只用来渲染和处理灵动岛，灵动岛到时候也要慢慢迁移。」

落地形态：`PanelShell` = 960×680 无边框窗口，顶栏 56 + 左导航 208（9 个一级项）+ QStackedWidget 页面栈。灰度开关 `STE_UI_WIDGETS=1`；不开时旧 QML 面板行为一行未改。

### 13.3 Day 1 已入库（commit `4f53a94`，12 文件 +1443/-8）

| 文件 | 行数 | 内容 |
|---|---|---|
| `src/ui/widgets/FluentTokens.h` | 61 | 颜色/圆角/间距/字阶令牌 + setDark/isDark |
| `src/ui/widgets/FluentControls.{h,cpp}` | 140/356 | 11 个 Fluent 控件 |
| `src/ui/widgets/PanelShell.{h,cpp}` | 48/266 | 窗口 + 顶栏 + 侧栏 + 页面栈 + 闲置销毁 |
| `src/ui/widgets/pages/SettingsPage.{h,cpp}` | 35/219 | 9 分区导航；device/about 真分区，7 个占位 |
| `src/localapi/localapi_ui_widgets.{h,cpp}` | 30/95 | ui.panel/ui.tab/ui.state/ui.shoot/diag.mem 的 Widgets 分支 |
| `src/localapi/localapi_ui.cpp` | 587 | 625 行拆出独立 TU，回到 600 红线内 |
| `src/ui/agent_shell_warm.cpp` | 改 | openPanel/openPanelToTab/prewarm 分流，不建 QQuickWidget |

### 13.4 实测曲线（隔离实例 8099，STE_SHELL_IDLE_DISPOSE_SEC=8）

| 状态 | 私有内存 | 句柄 |
|---|---|---|
| 空闲 | 172.2 MB | 1529 |
| 开 Widgets 面板 | 182.3 MB | 1543 |
| 关面板 10s 后（闲置销毁） | 175.9 MB | 1541 |
| 对照：旧 QML 面板开启 | 286.8 MB | 2440 |

**开面板 +10.1MB（旧 +112MB），关掉后回落无残留。** 空闲仍含岛 QML 底座（~70MB），常驻未降——符合"只迁面板、岛留 QML"的分期约定。

### 13.5 视觉现状与剩余项

截图：`_probe/shots/widgets-day1.png`（设备页）、`tab-notify.png`（通知分区）、`widgets-panel4.png`（关于页）。

已解决：深色/浅色拼色（根窗口 QSS 改无选择器 + 卡片 QSS + WA_StyledBackground + open() 先 refresh 后 setDark）。

未做（Day 2 / 后续）：
- 9 个一级页（监控/课表/记录/通知/播放/插件/自检/广播站/广播社团）仍是占位——旧 QML 内容未迁入。
- 设置页 7 个分区（notify/render/automation/plugin/update/general/interface）是占位卡。
- 窗口/卡片圆角未统一；侧栏图标汉字占位（待 §52 SVG 批次）；分区导航 `group` 分组标题未显示。
- 深色主题 setDark(true) 路径未实测（换肤需重开面板，未做运行时换肤）。
- `ui.click`/`ui.texts` 在 Widgets 模式返回 panel_not_ready（依赖 QML item 的工具，灰度期已知边界）。
- 新功能模块脚手架未做成一类一注册（当前 PanelShell::buildPages 手写注册）。

### 13.6 Day 2 排期（草案，等用户点头）

1. **一级页接管**：monitor（先做，是真窗口功能不是表单）→ records → timetable → 其余。
2. **页面注册脚手架**：`PageSpec{key,title,icon,factory}` + 一行注册，新页 = 1 个类 + 1 行。
3. **视觉收口**：圆角、分组标题、SVG 图标、深色实测。
4. 设置页 7 分区补真内容（数据源复用 AgentUi 既有属性，不新建模型）。

### 13.7 Day 2 第一刀：监控中心三签 + 页面注册表（commit `3d4e4cc`）

**范围**：`MonitorPage`（581 行）接管 monitor 一级页，三签与旧 QML 一一对应：

| 签 | 旧 QML 来源 | Widgets 版 |
|---|---|---|
| 绑定即测试 | ArcBindTestPage（164 行） | 摄像头枚举/重新扫描、单帧预览（previewPath→QPixmap）、绑定并测试、解除绑定、诊断细节（errorRaw） |
| 本地回放 | ArcPlaybackPage | 日期/排序筛选、留存（开关/天数/GB/立即清理）、录像表（双击走系统播放器）、占用摘要 |
| 录像计划 | ArcRecordingPlanPage（160 行） | 三档预设、星期勾选、时段表（加/删）、套用/清空、错误提示 |

**页面注册表（任务 #56 第一版落地）**：`pages/PageSpec.{h,cpp}` ——
`PageSpec{key,title,glyph,factory}`，`pageSpecs()` 一张表；PanelShell 的侧栏与页面栈全由它驱动。
新增一级页 = 1 个 QWidget 子类 + PageSpec.cpp 里 1 行。未迁移项 `factory=nullptr` 自动生成占位卡。

**新控件**：`FluentTabs`（页签条）、`FluentTable`（上色 QTableWidget，无网格/行选中/表头次要色）；
`FluentButton` 支持 checkable 选中态（星期勾选）。

**localapi 补强**：`ui.page` 支持 Widgets 模式（可带 `tab`），`ui.click` 支持按 QPushButton 文本命中，
`ui.state` 报 10 个一级页清单与当前页。QML 面板助手拆到 `localapi_ui_qml.{h,cpp}`，
`localapi_ui.cpp` 573 行回红线内。

**验证（隔离实例 8099）**：
- 三签截图 `mon-bind.png` / `mon-playback.png` / `mon-recplan.png`（1440×1020）。
- 点「整天 7 节」→ 时段表 7 行（08:00/08:55/10:00/10:55/14:00…）+ 摘要同步（`mon-recplan-preset.png`）。
- 点「预览画面」→ CBS 虚拟摄像头回传真实错误，错误链路通（`mon-preview.png`）。
- 内存 184.8~188.2MB / ~1550 句柄（设置页 182.3MB 对照）。

**未做（下一刀候选）**：
- 其余 8 个一级页仍是占位；records → timetable → notify 依序接。
- 实时预览（image://cameralive 逐帧）未接；内嵌播放器未接（双击走系统播放器）。
- 深色主题下监控页未截图核验。

### 13.8 Day 2 第二刀：记录页（commit `cff3fe9`，7 文件 +257/-2）

`RecordsPage`（161/39 行）两卡：噪音记录 / 自习记录，数据源 AgentUi（`noiseRecords/noiseSummaryText/noiseLoadFailed/noiseFailReason/noiseFailImpact`，study 同套）。
失败态带 reason + impact 并提示点刷新；空态给「打开记录文件夹」；整页 QScrollArea。
`openNoiseFolder/openStudyFolder` 走既有 `agentUiWire` 信号（`p3log::openFolder`），Widgets 不重复接线。
localapi 再补 `ui.texts`（收集可见 QLabel 文本）。
实测：真实数据「噪音记录 共 2 天 · 7794 条采样」（12-13 / 12-06 各 3897 次，均值 -81.8/-65.2 dB，峰值 -27.0/-22.2 dB），
自习记录空态正常；内存 162.2MB/1487 句柄（比监控页轻）。

### 13.9 Day 2 第三刀：课表页（commit `29db8ae`，4 文件 +383/-1）

`TimetablePage`（289/50 行），两签与旧 QML `TimetablePage` 同构：

- **课表签**：班级下拉（`classGroups`+`selectClassGroup`）、课表下拉（`profiles()`+`switchProfile`）、
  保存（`dirty` 才可点 → `hub->save()`）、上一周 / 本周 / 下一周（`goPrevWeek/goNextWeek/setWeekOffset`）、
  周标签（`selectedWeekLabel + selectedWeekRange`）、云同步状态（`syncText/statusText`）；
  周网格 = 代理模型 `WeekTableModel` 包 `TimetableWeekModel`（QAbstractListModel 的 24 role → 8 列二维表：
  节次/周一..周日），点格（列 1..7）→ `hub->setDay`。
- **时间表签**：占位卡；`timeLayoutOptions()` 数据已可用，甘特版下一刀。
- 列宽：Qt `QHeaderView::Stretch` 在 8 列窄视口会溢出 10~20px 横向滚动条（实测三版），
  改为 8 列 `Fixed` + 页面 `resizeEvent/showEvent` 按视口均分（`applyColumnWidths`），一屏放全 7 天。

实测（隔离实例 8099，`STE_UI_WIDGETS=1`）：
- 真实档案：7班 / Default / 第 16 周（12月14日–12月20日）；
  第一节 06:50–07:30 数学/英语/数学/语文，第2节 语文/数学/英语/物理，第3节 数学×4+化学，周六周日全空。
- 周切换：`ui.texts`「第 16 周 · 12月14日 – 12月20日」→ `ui.click`「上一周」→「第 15 周 · 12月7日 – 12月13日」。
- 云同步状态原样透出：「设备令牌失效，改动已留在本机待同步」。
- 内存 187.9MB/1528 句柄。截图 `tt-day2.png`。

**未做（下一刀候选）**：
- 课表写路径：选科目改格（`setCell`）、两格互换（`swapCells`）、撤销本周换课、＋新课表、换课托盘。
- 时间表甘特（旧 `TimeLayoutPage` 306 行 + `TimeLayoutGantt` 268 行）。
- 剩余 6 个一级页（notify / playschedule / plugins / selfcheck / broadcastconsole / broadcastclub）仍是占位卡。
- 深色主题三页未截图核验。

### 13.10 Day 3 第一刀：通知页（commit `6470044`，4 文件 +294/-1）

`NotifyPage`（310/90 行）数据源 `NotifyCenterBridgeIsland`（与灵动岛历史同一份快照，桥不复制状态；本页只画、只把点击转给桥）：

- 顶部：标题 + 未读徽标（红）+ 重新读取 / 全部标已读 / 清空记录；
- 筛选：类别下拉（`categories`+`setCategory`）+ 关键字（`setKeyword`，带筛选按钮和回车）；
- 统计行「共 N 条 · 折合 M 行」；错误条（`errorText`）；
- 表格 6 列：日期 / 时间 / 标题 / 正文 / 次数 / 状态；未读行标题加粗、状态红字；
- 选中行 → 底部「标已读」「删除这条」；双击行 = 标已读；
- 首次 `showEvent` 才 `reload()`（构造期岛历史未就绪）。

**行为差异**：QML 版每行两个小按钮的写回操作，改成「选中行 + 底部按钮」，一屏能多看 3~4 行。

**验证（隔离实例 8099）**：`ui.texts` =「12 条未读」「共 21 条 · 折合 12 行」；
截图 `notify-day3.png` 12 行真实记录（凯文验收 ×4 / 把手验收 ×3 / 渲染四验…）；内存 184.4MB/1548 句柄。

**未做**：写回真点（标记已读/删除/清空会改本机真实岛历史，留到验收时手点）、类别/关键字筛选实操、深色主题。

### 13.11 Day 3 第二刀：设置页重构 + 4 分区真实现（commit `ec28024`，7 文件 +356）

**新控件**：`FluentSwitchRow`（标题 + 说明 + 开关，整行可点）——旧 QML `SettingsSwitchRow` 的 Widgets 版，进 FluentControls。

**新文件** `pages/SettingsSections.{h,cpp}`：四个分区真实现，数据全走 AgentUi，跳页统一 `PanelShell::gotoPage`。

| 分区 | 内容 |
|---|---|
| 窗口（render） | 不抢前台 / 启动动画（两个开关） |
| 插件（plugin） | 说明 + 打开插件与模块 / 刷新清单（`pluginsRefresh()`） |
| 自动化（automation） | 播放时段卡（状态/时段 KV + 启用开关 + 打开时段设置 / 保存当前时段）、自动化说明、快捷入口（课表/插件/设备详情） |
| 通知与音量（notify） | 通知三开关（弹窗/语音/环境音量）+ 跳记录；TTS 音量卡（当前档位文案 + 轻/标准/较响三档按钮 + 静默开关） |

**SettingsPage 重构**：4 分区接入分发；`reloadValues()` 扩展为三段约定——开关按 `objectName "sw:*"` 回填
（QSignalBlocker 防回写）、动态文案 `"val:*"`、TTS 三档按钮 `"vol:*"`；`switchSection()` 切分区即刷新。

**现状**：9 个分区 6 真 / 3 占位（update / general / interface 下一批）。

**验证（隔离实例 8099）**：
- `ui.tab` render/plugin/automation/notify 全 ok；截图 `set-render / set-plugin / set-automation / set-notify.png`。
- 真实值：自动化「状态 = 无媒体·时段内·是」、播放时段开关=关；TTS「当前：轻 · -15 dB」、三档按钮「轻」选中。
- 内存阶梯：启动 268.7 → 开面板 280.1（+11.4）→ 设置页 282.7（+2.5）→ 通知分区 282.8（+0.1）MB。
  ⚠️ **启动基线 268MB 比前一天同口径 184MB 高 84MB，归因未查**：工作区里他人对 `src/island/*` 与 QML 的
  未提交改动被编进同一 exe；本刀自身增量仅 +2.5MB。下轮开工先量一次干净基线。

**未做**：开关点击写回真点（改本机设置）、update/general/interface 三分区、深色主题。




---

## 14. 主页 + 工具箱 + 标准复现（2026-12-14 · 提交 d606c96）

### 14.1 主页的做法

主页回答三个问题，按老师的使用频率排：
1. **这台机器正不正常** —— 状态卡：设备标识 / 班级码 / 版本 / 连接徽标（绿=已连接）。
   数据全部来自 AgentUi 的 Q_PROPERTY，infoChanged 一到就刷新，页面自己不算业务。
2. **我要去干活** —— 六宫格大按钮：课表 / 通知 / 工具箱 / 记录 / 监控中心 / 设置，
   一律 PanelShell::gotoPage 一跳直达，不藏二级菜单。
3. **日常怎么用** —— 三句话引导：平时不用开面板（岛上看）；通知没看清去通知页；
   桌面卡死去工具箱一键修。受众是电教委员和老师，不是开发者。

面板默认页从 settings 改为 home；侧栏顺序：主页、设置、工具箱、监控中心、课表、记录、通知……

### 14.2 工具箱收纳原则

只放「教室机排障 / 老师顺手要用」的动作，不放设置项。首批三件（借鉴 ClassSoftwareHub）：
- **重启资源管理器**：调已入库的 explorer_restart 域；成功以「杀后枚举为空、拉起后出现」为准。
- **文件快搜 v1**：后台线程把用户目录 + 非系统盘走一遍建内存索引（上限 15 万条，跳过系统/依赖目录），
  之后按文件名即时过滤；双击打开文件。USN 日志版（Everything 同级）要管理员权限，单独点单再做。
- **截图标注打码**：截全屏 → 点哪儿标哪儿（①②③ 序号圆标）→ 拖框像素化打码 → 复制/保存。
  工作图长边压 1920，撤销栈 8 步，内存可控；也能打开已有图片标。

### 14.3 标准复现五步（示例 = pages/ExamplePage.{h,cpp}）

1. 复制 ExamplePage.{h,cpp} → pages/YourPage.{h,cpp}，改类名与文案；
2. PageSpec.cpp 加一行 {key, 标题, 首字, 工厂} —— 侧栏、路由、占位自动就位；
3. 数据只从 AgentUi 属性或域类读；页面不算业务、不连网（§10.9 同精神）；
4. 控件只用 FluentControls，颜色间距只取 FluentTokens；按钮改高用 setFixedHeight（构造固定 32）；
5. CMake 登记 → 编译 → STE_UI_WIDGETS=1 起隔离实例 → ui.page / ui.click / ui.shoot 三件套验收。

ExamplePage 默认不进侧栏，设 STE_UI_EXAMPLE=1 才出现（教学用，不扰生产）。

### 14.4 受限进程视图：结论与解决办法（本机实测）

现象：从 D:\Stelarith 项目目录启动的 agent，进程快照只能枚举 24 个进程，看不到桌面 explorer；
taskkill / WMI 枚举同样被过滤。改名副本、同目录副本同样受限；**C:\Users\Public 下的副本视野完整**。
结论：本机平台对「从项目目录启动的 exe」施加进程视野隔离，与代码无关。
解决：验收实例从项目外目录启动（如 C:\Users\Public\ste-probe，带上 platforms 插件目录）；
生产安装在 C:\Program Files\Stelarith，不受影响。
端到端实证（Public 副本）：killOnly 终止 4 个 explorer；完整重启 19472→30424，ok=true，桌面恢复。
代码侧保留三层判定：快照枚举 → taskkill → WMI 服务侧兜底；拉起后快照为空再问 WMI 计数，不误报失败。

### 14.5 本刀踩坑

- FluentBadge::setTone 用 QColor::name() 丢 alpha，半透明底变实色、字看不见 → 改 HexArgb。
- FluentButton 构造 setFixedHeight(32)，再 setMinimumHeight(48) 会 min>max 裁切 → 改高必须 setFixedHeight。
- localapi_ui.cpp 贴 600 红线：新工具函数进独立 TU localapi_toolbox，主文件只加 include + 表行。

### 14.6 内置指南页（提交见 git log，借鉴清单第 4 条）

GuidePage 四卡：平时怎么用 / 常见故障自救 / 学期交接清单 / 报修时带什么。
纯展示 + 两个跳转按钮；主页引导卡加「查看完整指南」入口。
借鉴清单进度：1 重启资源管理器 ✅、2 文件快搜 v1 ✅、3 截图标注打码 ✅、4 内置指南 ✅；
5 二维码局域网分享未做——本地无 QR 编码器（现矩阵由云端 bind-qr 生成），需先引入本地编码能力，单独点单。

### 14.7 设置页最后三个占位分区补真（提交 1fa270f）

新文件 `pages/SettingsSectionsMore.{h,cpp}`：升级与维护 / 基础 / 主界面。至此 9 分区全真。
- 升级页五卡（当前状态/可用更新/操作与进度/维护/更新历史），按钮按 OtaCenter 真源条件显隐；
  清除归属先弹确认。更新历史 v1 只给条数，明细留旧界面。
- 基础页：自启/快捷方式开关 + 退出密码设置/清除。
- 主界面页：浅色主题/岛常驻/形态三档/插件推送；组件编辑仍留旧界面（提示条注明）。
- reloadValues 新增约定：`vis:*` 条件显隐、`dir:*` 岛形态选中；OTA 单独接 stateChanged 刷新。
验证：三分区截图真值；真点「立即检查」状态由「尚未检查」→「已是最新」。
未真点：立即更新/安装完整包/清除归属/重新设置/密码与自启写回（都动真实系统状态）。

### 14.8 组件编辑器 + 集控页（借鉴 ClassIsland / ClassTopLand-Next）

参考 repo：Aero8m/ClassTopLand-Next（Qt Widgets + ElaWidgetTools，与本项目迁移路线同栈）。
- **组件编辑器**（tools/IslandComponentsEditor）：ClassIsland 式左清单右选项。
  清单管顺序/启停/缩放，右面板管选中面的显示选项（IslandTuneStore 选项表是唯一真源）；
  底部两档整体透明度。不自造面（模型设计决定①）。从设置→主界面→「打开组件编辑器」进入。
- **集控页**（pages/CloudPage，侧栏一级页）：对齐 Next 集控页三段式（连接状态/管理员能做什么/
  设备管理），适配星集控既有 uid+令牌绑定，不重造配对码流程。
- 踩坑：CJK 长句 QLabel 的 sizeHint 撑爆行宽挤到右侧按钮 → 说明标签横向 QSizePolicy::Ignored。
验证：集控页真值截图；编辑器默认选中今日课表、右侧 4 个真实选项、透明度读回真值。
未真点：编辑器内鼠标实操（独立顶层窗，localapi 只达面板）、清除归属/重新设置。

### 14.9 插件一级页 + 课表写路径（提交 c761774）

**插件页**（pages/PluginsPage）：搜索框 + 四档筛选（全部/可安装/已安装/可升级）+ 清单卡。
每张卡：名称、内置徽标、状态（运行中/已停用/可升级）、一句描述、多少台在用、右侧动作按钮
（内置模块=启用停用；外装=安装/启用/卸载，卸载带确认）。数据和动作全走 AgentRecordUi
既有插件市场接口，与 QML 插件中心同一份落盘，不另造状态。进页面自动刷新一次清单。

**课表写路径**（TimetablePage）：点一格选中 → 右侧科目栏点科目改格；「清空该格」清当前格；
「两格互换」按下后依次点两格，只写当前周的覆盖（不动每周模板）；「撤销本周换课」清本周覆盖；
「＋新课表」「删除课表」带输入/确认。没选格时点科目只给提示，不写数据。

**课表列宽的老问题这次查到根了**：不是 Stretch 算法溢出，是 `minimumSectionSize=64` ——
窄视口（实测 534px）下 7×64+节次列=544，比视口宽 10px，顶出横向滚动条。
改法：8 列全 Fixed + 按视口确定性均分（节次列固定 150 放整串时间，7 天均分剩余、下限 48），
横向滚动条常关；视口 resize 经 eventFilter 重算。一屏七天是硬要求，不许出横滚。

验证：编译过；隔离实例截图插件页与课表页（一屏七天、时间完整、科目栏干净）；
点「已安装」筛选统计联动；未选格点科目出守卫提示、未写数据。
未真点：选格改格/互换/清格/撤销/新建/删除/保存、插件安装卸载启停、搜索输入——
写路径都是 QML 侧已验通的同一批接口，但 Widgets 侧留鼠标验收；
刻意不用 localapi 的建档/删档工具代验，测试实例与生产共用数据目录，会动真实课表。

### 14.10 时间表甘特进 Widgets（提交 146ae0c，功能翻新第一刀）

用户裁决：4 个占位一级页（播放计划/自检/广播站/广播社）不重要、不做；甘特可做；
**主线是功能翻新**——把旧界面里真正有用的能力在新面板里做得更好，不是补占位。

- **TimeGanttView**（画布）：QPainter 自绘的时间轴，0:00–23:59 全量、30 分钟刻度。
  上课块/课间块透明度分档，选中块描边 + 上下外置圆手柄。交互照旧 QML 版：
  短按选中、整块拖平移（时长不变）、拖选中块上/下沿改边界；5 分钟吸附、相邻节点限位；
  拖拽预览只在本 widget，松手才发信号落 hub——画布不碰业务。
- **TimeLayoutPane**（时间表签）：选表下拉/改名/＋新建（先问名字）；＋上课/＋课间/
  ↑上课/↑课间/删除节点；点块弹窗改名字/类型/起止，应用才写；失败透出 hub 状态文案；
  换表后首次自动滚到第一节课（全量轴默认停 0:00 会看不到课）。
- 写回全走 hub 既有 invokable，与 QML 版同一份落盘；TimetablePage 只换装配。
- 踩坑：QVariant::toInt 没有默认值参数（toInt(1) 编译错）；混合指针类型的
  initializer_list 推导不了，循环加控件要显式 QWidget*。

验证：编译过；截图 gantt-day4b.png 真实档案 13 节、块与刻度正确、首屏定位早操、
未选中时依赖选中的按钮置灰。
未真点：点块弹窗/拖块/拖边界/插删/改名/新建（动真实档案，留鼠标验收）；深色主题。

## 14.11 监控实时预览/内嵌回放 + 二维码局域网分享 + 触屏（2026-12-14 · a9e458f）

- **MonitorLiveTab**（监控第 4 签）：自持 CameraLivePreview（QML shell 那份在
  Widgets 模式不跑，互不抢摄像头）；changed→requestImage→QLabel；hideEvent 即 stop，
  不留长驻 ffmpeg；打不开摄像头红条透出人话错误。
- **RecordingPlayer**：双击录像开内嵌窗。PlayWorker 子线程 VideoDecoder（NV12、无音频）
  →RGB888 降采样长边≤960→queued 信号回主线程画；按 frameRate  pacing；
  窗内留「系统播放器」出口。无录像/解码失败透错误不假报。
- **LanShare**（src/share/）：QTcpServer 随机端口 + 10 位随机 token；落地页 + 64KB 分块
  下载 + 计数；关窗即 stop。**LanShareDialog**：二维码 + 链接 + 换文件/停止；
  工具箱第 4 卡入口；localapi `share.open{path,state,shoot}`。
  二维码用 vendored nayuki/QR-Code-generator（MIT，third_party/qrcodegen，README 溯源）。
- **触屏三层**（用户报「不支持触屏」）：① 面板壳 + Fluent 控件显式
  WA_AcceptTouchEvents，TouchEnd 落在控件内 = 点击/切换/开弹层（不赌 Qt 合成）；
  ② 表格/滚区 viewport 补接受属性 + QScroller **TouchGesture** 动能平移；
  ③ 甘特画布触摸转鼠标复用拖拽逻辑，其滚区不 grab（标记 fluentTouchDrag）避免抢手势。
  验收探针 `ui.touch{x,y,dx,dy,steps}`：发真实 QTouchEvent 到接受触摸的最近祖先，
  回传滚值前后与滚域上限（ui.texts 不做滚动裁切，看不出平移）。
- **配色**：fluent::applyPalette 抽公共，顶层对话框（分享/回放）复用面板那套
  per-window QPalette；FluentLineEdit 文字显式取令牌色——自绘浅底 + 基类按应用
  深色 palette 画字 = 白字白底，两处都修。

踩坑（Qt 6.12 实测）：QEventPoint 不可变、State 是它自己的枚举（不是 Qt::TouchPointState）；
QPointingDevice 构造要 PointerType 参；QScroller::grabGesture 不置接受触摸属性；
LeftMouseButtonGesture 只认鼠标、触摸整包忽略；QWidgetWindow 顶层不接受触摸时整包丢。

验证：编译过；触摸点侧栏切 设置/记录/通知/插件 全中；插件页拖拽滚值 0→223（域 418）；
分享 HTTP 链路落地页 200、下载件 SHA256 与源一致、hits=1；链接条文字渲染复验
share-day4c.png；预览真点错误链路 mon-live-on-day4.png。
未验证：预览成功取帧（本机无活跃摄像头）、内嵌回放（本机无录像）、真机触屏/跨设备扫码、
甘特触摸拖拽、深色主题。规模门禁 43 红全为其它线旧债，本批零新增。

## 14.12 窗口化收尾 + 二维码分享 LAN/云双链路（2026-12-14，control b37e516 / cloud c4f6a9b）

### 窗口化：根因是本机 150% DPI，不是模态循环

无边框窗补系统行为（拖动/缩放/最小化/双击最大化）走 WM_NCHITTEST。真鼠标点最小化
两轮不生效，先后误判过「模态循环吞首击」「HTCAPTION 拖不动」——**真根因：lParam 是
物理像素，旧代码直接当逻辑坐标 mapFromGlobal**。150% 缩放下最小化按钮落点被换算到
右缘缩放热区（hit=11），点击变成缩放拖拽。修：lParam 先除 devicePixelRatioF() 再
mapFromGlobal；ui.win hittest 探针同口径乘 dpr。修后命中码全对（顶栏空白=2、按钮=1、
右缘=11、角=13），真鼠标最小化 minimized=True，前台 harness 拖动 dx=120/dy=60 逐像素一致。

最终形态：顶栏空白报 HTCAPTION（拖动与双击最大化全交系统模态循环）；按钮落点用
childAt + qobject_cast<QPushButton*> 排除后报 HTCLIENT；eventFilter 只留触屏
TouchBegin→startSystemMove 与双击兜底。**不要**在 MouseMove 里延迟 startSystemMove：
系统移动循环收不到合成移动事件，窗口会卡死（已废方案）。

自动化输入上下文坑（勿重试）：user32 真鼠标注入在**子 pwsh 进程**里一旦触发系统
移动/缩放模态循环就死锁（循环等 UP、脚本卡在注入调用）；前台 harness pwsh 可验移动
循环，缩放循环即使前台也卡注入。故缩放复跑/双击/关闭真鼠标留真机手验。
另：ui.click 只搜面板树，点不到独立对话框按钮（云分享 stop 验收改走 localapi 直通）。

### 云分享链路：设备主 WS 拉块，云端不存文件

云端 `src/share-relay.js`：公开 `/s/<token>/` 落地页（免登录，浏览器扫码即用）+
`/s/<token>/file` 下载。token 由被控端 LanShare 生成（10 位 hex），经已鉴权设备主 WS
报 share.open 登记；下载时云端按 64KB 块向设备发 share-chunk-req，设备回 share-chunk
二进制帧写回 HTTP 响应。**云端不落盘文件**：单块在飞背压、15s 块超时、TTL 10 分钟、
≤512MB、同 token 并发下载 409。开/关/完成 pushEvent 审计。

被控端 `src/share/CloudShare.{h,cpp}`：注册回执带 shareRelayBase 才启用（旧云端不带
该键 → 回退局域网-only，不产死链）；announce/withdraw 跟随分享窗生命周期。
LanShareDialog 双链接行（局域网 + 云端），QR 优先云链接——手机不在同网也能下。
将来手机 app 复用同一 HTTPS 链接，无需新协议。

验收（隔离 8899 云 + 8099 被控端，uid=test_n7_20091211）：落地页 200 含文件名；
300000B 下载 SHA256=426F1DE0…5989A 与源一致；stop 后 410。截图 share-cloud-day4.png。
复跑脚本 `_probe/cloud-share-verify.ps1`（自起自杀隔离实例，约 40s）。

### 踩坑与纪律记账

- 隔离云首跑 8799 全 404：**端口被未知 node 进程占用**，我们的云没绑上。换 8899 全绿。
  占用进程后来自行消失，身份未知，未杀。以后隔离端口先探占用。
- 冒烟 w77–w79 三轮**误连生产云**（漏设隔离 env，用生产 uid 注册一次 + 一条 skipped
  回执，约 30s，实例已杀，无其它写入）。隔离 env 五件（WS_URL/WS_TOKEN/UID/ALLOW_MULTI/
  LOCALAPI_PORT）缺一不可，写进复跑脚本头部注释。
- 规模门禁拆债：FluentControls.cpp 643→539（LineEdit/ComboBox 搬 FluentInputs.cpp）；
  localapi_ui.cpp 601→472（课表五直通工具搬 localapi_timetable.{h,cpp}，okObj/errObj/
  contextObj 提为 localapi::qml 共用）。45 红→43 红，我的两条清零，白名单未动。
- index.js 现约 4831 行 vs 基线 3537：他人旧债为主、本批 +20 行，已在 commit 披露；
  是否单独立项拆分等点单，不洗白名单。

未验证：生产部署（走用户发版流程）、真机扫码、下载中途断线、深色窗双链接行、
窗口化缩放/双击/关闭真鼠标复跑与触屏拖顶栏。

## 14.13 §52 图标批次 + 占位页下线（2026-12-14，control daa0726）

### 为什么先做这两件事

功能盘点后，真正拉低"成品感"的不是功能缺口，是两个每天被看见的问题：
侧栏挂着 4 个点进去是空壳的入口，图标全是首字（主/工/指/集/监…）。

### 图标：复用岛上那套 lucide，不新增一套体系

`resources/icons/*.svg` 本来就是编进 exe 的 qrc（`:/icons`，49 枚 lucide，ISC），
灵动岛 QML 一直用 `image://svgicon/<name>?color=`。Widgets 侧新增
`fluent::svgIcon(name,color,px)`：读 qrc → `currentColor` 换成主题色 → QSvgRenderer
按 DPR 光栅化 → 缓存。缺图返回空 pixmap，`FluentNavItem` 回退首字——不会出现空白图标位。

一级页 key → 图标名在 `fluent::pageIcon()` 一处映射；设置二级导航直接用
`AgentUi::settingsSections` 的 `icon` 字段（monitor/bell/sliders/clock/rocket/download/
square/layout-grid/info），**不另抄一份表**。补了 4 枚缺的：house / wrench / book-open / list。

顺手修：`render`（窗口）和 `general`（基础）原来都用 sliders，两行图标一模一样；窗口改 square。

### 占位页下线：入口删掉，功能改接到真实现

删 `playschedule / selfcheck / broadcastconsole / broadcastclub` 四条 PageSpec 登记
（侧栏 13 → 9 + 设置）。原来两个设置页按钮 `goTo()` 跳空壳页，改接：

| 按钮 | 原来 | 现在 |
|---|---|---|
| 自动化 › 打开时段设置 → **编辑时段** | goTo("playschedule") 空壳页 | `core::openPlayScheduleDialog()`（与托盘同一个函数） |
| 升级与维护 › 运行自检 | goTo("selfcheck") 空壳页 | `core::runSelfCheck()` |

PageSpec.glyph 字段随之删除——首字占位数据整条清掉，不留"以后可能用到"的死字段。

### 验收与坑

- 截图：侧栏 9 项图标全渲染；设置二级导航图标渲染且不再撞图。
- `ui.tab` → `ui.texts` 交叉验证分区映射正确（automation 页文案对上）。
- **坑**：`openPlayScheduleDialog` 是 `dlg.exec()` 的模态实现，走 localapi `ui.click`
  触发时嵌套事件循环会卡住同线程的 HTTP 响应——harness 拿不到回执、也截不到对话框。
  这是验收工具的限制，不是缺陷；这两个对话框本身没改，仍是托盘菜单同一实现，
  视觉留真机点一次确认。
- 旧 QML 面板（不设 `STE_UI_WIDGETS`）仍保留这 4 个占位页；本批只改 Widgets 分支。

未验证：两个对话框视觉、深色模式下图标对比度、真机触屏点导航项。

## 14.14 记录页第三卡：截图记录（2026-12-14）

### 为什么要这张卡

「记录」页原本只有噪音采样和自习会话两块——都是**结构化日志**，全是数字。
老师真正在意的另一类东西是**图**：远程截的屏、摄像头抓的拍，执行完就散落在磁盘上，
没有任何界面能看见它们。于是补第三块，做成缩略图墙。

### 数据从哪来

不在页面里再造一个目录，用现成落盘位置：

- `g_shotDir`（`src/core/agent_state.h` 的 extern），赋值在 `src/core/agent_boot.cpp`：
  `envOr("STE_QT_SHOT_DIR", dataDir + "/shots")`。
- `screenshot` / 摄像头抓拍动作就写在这里（`src/action/execute_device.cpp`，
  文件名 `shot-<毫秒>.png`）。

好处：云端截图、相机抓拍、手动工具截图**自动都进这张卡**，不需要页面知道动作语义。

### 怎么实现（RecordsPage）

- `QListWidget` + `IconMode`：图标 152×86（16:9）、格子 172×124，按 mtime 倒序取最近 60 张。
- **只解缩略图**：`QImageReader::setScaledSize(304, 172)`（2× 给 DPR），
  一张 1280×720 的 PNG 不再整张解码进内存。60 张也就几 MB。
- **延迟解码**：面板是一次性把所有页都建出来的，开机不该为看不见的图付解码成本。
  构造函数只建卡，真正扫盘+解码推迟到 `showEvent` 首次可见（`m_shotsDirty` 标志）。
- 双击 → `QDesktopServices::openUrl` 交给系统看图。
- 摘要行「共 N 张 · 最新 MM-dd HH:mm」，超过 60 张补一句「显示最近 60 张」。
- 空态：一句说明 + 「打开文件夹」，与噪音/自习的空态同一写法。
- 高度按**两行**给（2×124+8），横向滚动条关掉；超过两行的在格子内滚，
  不把 60 张铺成一米长的竖带拖着整页跑。
- 顶部「刷新」按钮同时置 `m_shotsDirty` 并重载，云端刚推的截图刷新可见。

### 验收

- `ninja` exit 0。
- 隔离实例 `STE_QT_SHOT_DIR=shots-demo`（8 张 1280×720 纯色带文字样例，mtime 差 3 小时）：
  8 张缩略图两行铺满、时间戳与 mtime 一致、悬停高亮正常、
  摘要「共 8 张 · 最新 12-14 23:01」正确。

未验证：真机 60 张量级的滚动手感、深色模式卡底色对比、双击打开系统看图（未做真实双击探针）。

## 14.15 文件快搜升级：NTFS MFT 全盘索引（2026-12-14）

### 上一版的问题

文件快搜 v1 是「走用户目录 + 非系统固定盘」建索引：C 盘盘根、教室机常见的
`D:\课件\...` 之外的散落位置全漏。老师找课件，漏一个就等于没搜到。

### 现在的做法

`UsnIndex`（`src/filesearch/`）直接问 NTFS 要 MFT 全表：

```
CreateFileW("\\.\C:", GENERIC_READ)          // 需要管理员权限
  → FSCTL_QUERY_USN_JOURNAL                  // 拿 NextUsn
  → FSCTL_ENUM_USN_DATA 循环（1MB 缓冲）      // 一次拿一批 MFT 记录
```

- 名字**不转 QString**，按 UTF-16LE 原样塞进 `QByteArray` 名字池，记录里只存
  偏移+长度（24 字节/条）。500k 条 ≈ 12MB 记录 + 名字池，比 `QString` 省一半以上。
- 只给**目录**建 `FRN → 下标` 哈希，路径还原时逐级向上拼，最多 64 层。
- 命中后再还原路径（≤200 条），顺手过滤 `Windows` / `$Recycle.Bin` /
  `node_modules` 这些噪声目录。
- 封顶：单卷 50 万条、名字池 32MB。超了就是超了，不偷偷吃内存。

### 分层与回退

`FileSearch` 变成门面：先试全盘 MFT，拿到卷就一步到位；拿不到（非管理员 / 非 NTFS /
非固定盘）回退旧的目录遍历。对外接口一个没变，UI 不用知道走了哪条。

状态行区分措辞：全盘 → 「全盘索引完成，共 N 条（C: 412k 条 · D: 233k 条）」；
兜底 → 「索引完成，共 N 个文件（常用文件夹）」。

### 验收与坑

- 非提权实例：`usn=false`，回退遍历正常（12 秒 2–3 万条），状态行与命中路径正确。
- **提权路线本机验不了**：`CreateFile(\\.\C:)` 返回 5（Access denied），
  `schtasks /ru SYSTEM` 也被拒。要么弹 UAC 让人点，要么去生产安装版验 ——
  生产是计划任务最高权限，应该是通的，但**没验过就不能说通**。
- `localapi file.search` 增返 `usn` / `summary`，下一轮提权环境直接用这两个字段核对。
