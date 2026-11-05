# Stelarith Admin（管理端 · admin）

星集控**新管理端**（用户 m07138 点单「管理端实在是不行了，重新搭建，不参考原来的管理端代码，搞好框架后以 admin 命名管理端重写，以被控端已有功能为准开发」）。

> **并存关系（第一原则）**：本工程与现役 `Stelarith-viewer-qt`（用户 m07138 裁决「立即停用，源码只读保留、不删」）**并存**，不参考其代码、不改动、不切流。后端连 `Stelarith-admin-server`（默认 8855），与现役生产云端 `Stelarith-cloud`（8788）并存。验收只在隔离实例（8871 + 假被控端）跑，不碰生产。

## 一、用户裁决对照（load-bearing）

| 裁决 | 落地 |
|---|---|
| 工程/target/exe/主窗口统一 `admin` | `project(admin)` / `qt_add_executable(admin)` / `bin/admin.exe` / `qml/AdminMain.qml`（QML 模块 URI `Admin`） |
| 唯一设计语言 `qtshadcn`，**md3 废弃必删** | `add_subdirectory(third_party/qtshadcn)`；全部组件与 token 来自 `import QtShadcn`；`main.cpp` 必须 `QQuickStyle::setStyle("Basic")` |
| 核心 6 页先跑通 | 设备/总览、控制、通知/岛、媒体/课件、计划/自动化、设置；终端/批注/文件分发放二级面板或占位（不臆造表单） |
| 浅色默认 + 可切深色 | `QtShadcnTheme.mode` 默认 light，SettingsPage 的 `ShadcnSwitch` 写回 `ThemeManager.mode` |
| 外壳三栏（**本文件为唯一真源**） | 侧栏 **240** / 顶栏 **56** / 内容区 padding **24**；窗口 1280×800，最小 960×600 |
| 隔离实例端到端验收 | `scripts/_acceptance.py`：起 8871 后端 + 假被控端 + 六页离屏截图 + 协议断言，不碰生产 |
| 术语统一 | 全用「管理端 / 被控端 / 设备」，不用旧 viewer 的「教室机」 |

## 二、架构（§10.9 纯净 UI）

```
QML（只画图 + 调 Q_INVOKABLE）
  AdminMain.qml  三栏骨架 + StackLayout(6 页)
  components/    NavItem / StatCard / SectionCard / ActionGrid
  pages/         Overview / Control / Notify / Media / Plan / Settings
        │ context property: bridge / startPage / screenshotMode / startDark
        ▼
C++（大脑）
  AdminBridge    QWebSocket 连 /ws/admin，v1 信封 auth/devices/instruction/subscribe
                 处理 admin-ready / devices / devices-changed / device-offline /
                 subscribed / instruction-ack / error；/health 拉在线态
  DeviceModel    QAbstractListModel（9 role，§10.7 强类型）
  EventLogModel  QAbstractListModel（4 role，上限 200 条）
        │ ws + http
        ▼
Stelarith-admin-server（另工程，见其 README）
```

QML 不解析 JSON、不连网、不写业务判断；二进制帧在 C++ 侧只记账 + 上抛信号，**不解析内容**（帧内容属后端路由层职责）。

## 三、协议对齐（与 `Stelarith-admin-server` 逐字一致）

- 首条发 `{"v":1,"type":"auth","id":"","ts":ms,"payload":{"token":...}}`；服务端据此把该连接标记为 v1，后续全部回 v1 信封。
- 收：`admin-ready` → 拉 `/health`；`devices` → 整表替换（保留既有在线态，防重拉闪断）；`devices-changed` → 增量（新 uid 不在表则重拉）；`device-offline` / `subscribed` / `instruction-ack` / `error`；其余 emit `uplink` 原样上抛。
- 发：`subscribe{uid}` / `unsubscribe` / `instruction|command{uid,schoolId,classId,action,params}`（带 `a-<ms>-<seq>` id 配对回执）/ `devices`。
- 默认 `ws://127.0.0.1:8855/ws/admin`；令牌回落链 `ADMIN_ADMIN_TOKEN → CLOUD_VIEWER_TOKEN → dev-admin-viewer-token`，**不写死生产凭据**。断开 3 秒自动重连。

## 四、跑起来 / 验收

```bash
# 构建（Qt 6.12.0 msvc2022_64 + MSVC 14.51 + Ninja，脚本自带 vcvars 环境）
python scripts/_build_admin.py

# 隔离实例端到端验收（后端 8871 + 假被控端 + 6 页浅色 + 1 页深色截图）
python scripts/_acceptance.py
# 产物：build/acceptance/admin_*.png、RESULT.txt、server.log

# 单独起（连已有 8855 后端）
build/bin/admin.exe --url ws://127.0.0.1:8855/ws/admin --page overview
# 离屏截图：--screenshot out.png --delay 1600；深色覆盖：--dark（默认仍浅色）
```

`--dark` 只覆盖本次启动，用于给「可切深色」留像素实证，不改变浅色默认值。

## 五、验证证据（实跑，非推演）

| 项 | 结果 |
|---|---|
| `_build_admin.py` | **EXIT=0**，37 步含 qmlcache AOT + 链接 `bin/admin.exe`（1,131,008 B）；qtshadcn 在 Qt 6.12 可编过 |
| qmllint 11 个 QML | 无语法级错误（仅 unqualified-access 警告与 GBK 乱码噪声） |
| `_acceptance.py` | **22/22 PASS，0 FAIL**：L0 后端 /health 200、L1 假被控端在线、L2 八条协议断言、L3 六页截图 + 深色截图、L3b 明暗像素实证 `light=(255,255,255)` / `dark=(9,9,11)`、L4 幽灵设备不在 agentList |
| 六页视觉核验 | 中文正常、无重叠/溢出/方块；三栏骨架、卡片、状态点、Destructive 危险按钮配色一致；深色底 `#09090b` 文字对比度正常 |
| 后端零回归 | `node --test tests/*.test.mjs` 31/31、`tests/smoke.mjs` 30/0、`scripts/reverse-verify.mjs` 5/0 |

### 编译期三个真 bug（已修）

1. **most vexing parse**：`QNetworkRequest req(QUrl(m_healthUrl));` 被 MSVC 解析成函数声明 ⇒ `C2228`/`C2665`。改大括号初始化 `QNetworkRequest req{ QUrl(m_healthUrl) };`。
2. **Qt 6.12 constexpr moc**：三个 moc 合进同一 TU，`AdminBridge.h` 只前向声明 `DeviceModel`/`EventLogModel`，而 Q_PROPERTY 引用其指针 ⇒ `is_complete` 首次得 false 并缓存，触发 `qmetatype.h:381/385` static_assert。改 `#include "DeviceModel.h"` / `"EventLogModel.h"`（§10.4 模板实例化例外）。
3. **SectionCard 覆盖 default alias**：组件内 `default property alias body` 顶掉 `ShadcnCard.content`，导致 Header 自引用。改成不覆盖 default，由 ShadcnCard 内部 Column 统一排列。

### 验收期四个脚手架假失败（受控复现坐实，非产品 bug）

1. `QtShadcnplugin not found`：构建脚本只编 `admin` 单 target，未生成 qtshadcn 的 MODULE_LIBRARY。改**全量 ninja**。
2. 插件 LoadLibrary 126：`QtShadcnplugin.dll` 依赖 `QtShadcn.dll`（输出在 `build/` 根）。PATH 加 `build/` 根。
3. 截图中文方块 □□□：offscreen QPA 不挂系统中文字体。设 `QT_QPA_FONTDIR=C:\Windows\Fonts`。
4. L2 `0xC0000409` / L4 `/health` 超时：`ws.close()` 未落地就 `process.exit()`（libuv `UV_HANDLE_CLOSING` abort）；服务器 `stdout=PIPE` 从不排空，Fastify 日志写满管道阻塞事件循环。分别改「等 close 事件 + `process.exitCode`」与「stdout 重定向到文件」。

> L2 另有一条**断言写反**：`schoolOf(req)` 对系统身份无显式 `schoolId` 时回落 `tn_default`，假设备注册在 `school-A` ⇒ 不带 `schoolId` 查不到是**强隔离正确行为**。改成「`?schoolId=school-A` 同源」+「不带 schoolId 不跨租户泄漏」双断言，把写反的断言变成隔离正确性实证。

## 六、加减归档（2026-11-05）

**新增（22 个文件，全新工程，全部可 `git` 恢复）**

| 类别 | 文件 |
|---|---|
| 构建 | `CMakeLists.txt`、`scripts/_build_admin.py` |
| C++（6） | `src/main.cpp`、`src/AdminBridge.{h,cpp}`、`src/DeviceModel.{h,cpp}`、`src/EventLogModel.{h,cpp}` |
| QML（11） | `qml/AdminMain.qml`、`qml/components/{NavItem,StatCard,SectionCard,ActionGrid}.qml`、`qml/pages/{Overview,Control,Notify,Media,Plan,Settings}Page.qml` |
| 验收 | `scripts/_acceptance.py`、本 README |

**修改**＝无（新工程）。**删除**＝无。**未改动**：`Stelarith-viewer-qt`、`Stelarith-cloud`、`Stelarith-control-qt`、`shared-qml`、`third_party/qtshadcn`（只作为子目录编译，不写不提交其源码改动）。

后端配套修改（在 `Stelarith-admin-server/`，与本次同批提交）：`src/gateway/auth.js`（register 落 store）、`src/gateway/index.js`（握手 ctx 传 store）、`tests/_acceptance_agent.mjs`、`tests/_acceptance_ws.mjs` 两个新探针。

**行为差异**：新增了一个可连新后端的管理端桌面程序；不改变任何现役程序的行为、不切流、不停生产进程。

### 六之二、追加：设置页显示更新日志（2026-11-06 · 用户 m08463 第 1 项）

**需求**：用户「软件内显示更新日志」，裁决 `changelog_target`＝**两端都显示**（新 admin + 被控端）。

**新增（1）**：`Stelarith-admin-server/src/changelog.js`（107 行）——读 `Stelarith-cloud/ota-*.json`（与现役 `GET /api/public/ota` **同一份文件**，不复制、不另造真源）；`normalizeChannel()` 未知/空渠道归一 `stable`（与旧云端 `ota.js::manifestFileFor` 同口径，**不回落 alpha**，否则拼错渠道名就能读到未晋升版本，绕过渠道晋升纪律）。

**修改（5）**

| 文件 | 行为差异 |
|---|---|
| `Stelarith-admin-server/src/config.js` | 加 `OTA_DIR`（env `ADMIN_OTA_DIR`，默认空＝自动推根仓 `Stelarith-cloud/`）；后端单独搬走时可指过去 |
| `Stelarith-admin-server/src/rest/routes.js` | 加 `GET /api/public/changelog?product&channel&limit`；放 `/api/public/` 前缀 ⇒ 中间件放行不鉴权、只读文件不碰 store |
| `Stelarith-admin/src/AdminBridge.h` | 加 5 个 Q_PROPERTY（`changelogVersion` / `changelogNotes` / `changelogPublishedAt` / `changelogCount` / `changelogHistory`）+ `Q_INVOKABLE refreshChangelog()` |
| `Stelarith-admin/src/AdminBridge.cpp` | `setServerUrl` 同源推 `m_changelogUrl`；`onHealthReply` 按 `reply->url().path()` **分流**（不分流会把 changelog 当 /health 解析、静默清空在线集合）；新增 `refreshChangelog()` / `parseChangelogReply()`；`admin-ready` 后拉一次（不随 poll 反复拉） |
| `Stelarith-admin/qml/pages/SettingsPage.qml` | 110 → 219 行：根改 `Flickable`（四张卡在 1280×800 放不下，原 `ColumnLayout.anchors.fill` 会把末卡压出窗口且无法滚动）+ 新增「更新日志」卡（版本 Badge / 发布时间 / notes 多行 / 已发布版本数 / 刷新按钮） |

**验证证据（实跑）**

| 项 | 结果 |
|---|---|
| `node --check` 三个后端文件 | 通过 |
| `buildChangelog()` 直调 | `latest=0.6.69-alpha.1`、notes 205 字符、`realNL=8`（真换行）、`count=6` |
| `node --test tests/*.test.mjs` | **31/31** 零回归 |
| `scripts/_acceptance.py` | **28/28 PASS, 0 FAIL**（新增 L5 六条：端点 200/ok、带版本号、notes>20 字符、**notes 保留真换行**、entries 是历史数组、反向未知渠道归一 stable） |
| `tests/_changelog_reverse.mjs` | 干净版 0 失败；**四个坏版本全部变红**（notes 不取 / notes 吞换行 / 未知渠道回落 alpha / buildChangelog 不用 normalizeChannel） |
| `_build_admin.py` | EXIT=0（38 步含 qmlcache AOT） |
| 截图核验 | `admin_settings.png` 102379B：版本徽章 + 时间戳 + **9 行中文 notes 完整换行渲染** + 「已发布 6 个版本」；Flickable 生效 |

**两个纠正（本轮真踩）**
1. **未知渠道回落 alpha 是错的**：首轮 L5 反向断言直接失败（`unknown='0.6.69-alpha.1'`）—— 拼错的渠道名读到了最新未晋升版本。已改 `normalizeChannel()` 归一 `stable`，并把断言从「版本号不等」改成「`channel`/`latest.channel` 都是 stable」，语义更准。
2. **统一回调必须按路径分流**：`m_nam->finished` 是 `/health` 与 changelog 共用的单一槽，不分流会把 changelog 载荷喂给 `applyOnlineFromHealth`。

**被控端侧（同批提交到 `Stelarith-control-qt`）**：`qml/shell/pages/settings/SecUpdate.qml` 131 → 170 行，新增「更新日志」卡绑既有 `agentUi.updateNotes`（数据链 `ota_download.cpp:128` → `ota_update.cpp:114` → `agent_panel_data.cpp` → `agent_ui.h:68`，**零 C++ 改动**），空值用两条 Text 切换（不写三元，守该文件「QML 零逻辑」铁律）；`_build_agent.py` EXIT=0。

## 七、未验证 / 边界（如实记账）

- **真被控端端到端未做**：验收用假被控端（`_acceptance_agent.mjs`）模拟 v1 register + 心跳，未拿 `C:\Program Files\Stelarith\` 生产实例或真教室机连新后端。
- **69 个 action 未逐条实测**：6 页只覆盖高频指令的**下发链路**（`instruction-ack.sent>=1` 证明路由层找到在线设备），未验每个 action 在被控端的真实执行与回执内容。
- **PG / Redis / PM2 真服务未装未验**：后端骨架留接口，见后端 README §七。
- **未接公网 / 未做并发压测**：仅本机 8855/8871 可访，60 间教室 / 几百台设备是设计目标，未压测。
- **高阶页占位**：终端 / 批注 / 文件分发的交互表单按裁决放二级面板或占位，未实现（不臆造）。
- **「过时功能 / 灵动岛页面合理性」挂账**：用户 m07543 自定义答案未给具体文件/函数/页面，按「模糊就必须问我」硬指令**未臆断、未改动被控端**，待点单。
- **截图是离屏软件渲染**：`QTSHADCN_SCREENSHOT=1` 关阴影、`QT_QPA_FONTDIR` 挂系统字体；真机桌面 GPU 渲染下的阴影动效未截图核验。
