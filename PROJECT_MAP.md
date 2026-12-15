# PROJECT_MAP.md

> 状态：**CURRENT** ｜ 最后核对：2026-12-15 ｜ 维护：改顶层结构/入口时同步本文件
> **人类与 AI 的统一入口：[docs/wiki/index.md](docs/wiki/index.md)（浏览器看 docs/wiki/index.html）**。
> 那是 
ode scripts/gen-wiki.mjs 从代码采集的实时事实（版本/模块/门禁/债/提交），本文件只留它采集不到的判断口径。
> 旧版 300 行扫描稿（2026-11-08，含大量「待确认」）已移到
> `ai-docs/archive/PROJECT_MAP-2026-11-08-stale.md`；不要拿旧行号当现状。

## 1. 仓库

`D:\Stelarith\Stelarith-xingjikong-qt` 是 monorepo；三个 Qt 子工程是独立 git 仓（gitlink）。

| 工程 | 产物 / 端口 | 一句话 |
|---|---|---|
| `Stelarith-control-qt` | `stelarith-agent-qt.exe` | 被控端：教室机 / 广播机，控制、自机功能、自动化、本地 API 真身 |
| `Stelarith-viewer-qt` | `viewer-qt.exe` | 管理端：老师机 / 运维 / 广播站同学界面，只做一层壳 |
| `Stelarith-cloud` | `8788` | WS 中转 + 设备注册 + 指令 |
| `Stelarith-admin-server` | 站点 API | 账号 / 计划 / REST |
| `Stelarith-idp` | 账号 | OAuth / 身份 |
| `Stelarith-shared-qml` | 构建期拷入两端 | 灵动岛 / UI 基座 / Arc / 门禁 |
| `ui/qtshadcn` | `QtShadcn.dll` | 现役 QML 组件库（shadcn/ui 体系） |

## 2. 入口与构建

- Qt：**Qt 6.12 + CMake + Ninja**；无 `.pro`、无手写 `.ui`。
- 被控端：`pwsh -NoProfile -File scripts/build-control.ps1`（结尾必须 `BUILD OK`；顺带同步 shared-qml 进 build/qml 并跑 parity）。
  裸 cmake 会 C1083（缺 MSVC 环境），别绕过这个脚本。
- 管理端：`python Stelarith-viewer-qt/scripts/_build_viewer.py`。
- 被控端 C++ 入口：`Stelarith-control-qt/src/main.cpp`（只做装配；2026-12-10 实测 456 行）。
- 管理端 C++ 入口：`Stelarith-viewer-qt/src/main.cpp`（只做装配；2026-12-10 实测 897 行）。
- 被控端界面：**Qt Widgets 面板（ElaWidgetTools-Plus）**。`qml/shell` 已于 2026-12-15 整体删除，不再有 QML 应用壳；
  QML 只剩灵动岛（`Stelarith-shared-qml/island/`）、OOBE 向导、截图标注。
- 管理端 QML 壳：`qml/Main.qml` → `qml/shell/MainWindow.qml`。

## 3. 现行单一真源

| 主题 | 真源 | 说明 |
|---|---|---|
| 产品版本号 | `VERSION` | **四段 `大版.中版.小版.补丁`**（2026-12-14 用户手写规则）；六处副本由 `scripts/version.mjs` 写 |
| UI 组件库 | `ui/qtshadcn/` | 97 个 `Shadcn*` 组件；`import QtShadcn` |
| UI 令牌 | `Stelarith-shared-qml/ui/theme/Theme.qml` | 颜色/圆角/间距/字阶/动效；`pragma Singleton` |
| UI 包装层 | `Stelarith-shared-qml/ui/App*.qml` | 项目自有 16 件包装层，不是第二套组件库 |
| 灵动岛 | `Stelarith-shared-qml/island/` | 两端同源；`IslandTheme.qml` 是岛内实例令牌 |
| Arc 组件 | `Stelarith-shared-qml/arc/` | 计划作为唯一源；control/viewer 里的副本属待清理历史，见治理文档 |
| 广播站验收 | `ai-docs/docs/广播站平台/06-可开工清单与验收判据.md` | 播放器/灵动岛/歌词/pluginData 的判据 |
| 工程规则 | `AGENTS.md` + `ai-docs/工程治理与协作风格-2026-11-25.md` | 分工/红线/门禁/对话风格 |
| 体系重构 | `ai-docs/architecture-refactor.md` | 分层、维护面、通用逻辑抽取判据与分阶段清单 |
| 项目记忆 | `ai-docs/memory/MEMORY.md` | 长期事实，不存一次性任务状态 |

**冲突裁决**：结构/UI 以 `AGENTS.md` §9/§10 为准；工程卫生与协作以治理文档为准；两份冲突时先改文档再写代码。

## 4. 广播站平台（当前）

- 播放内核：`Stelarith-control-qt/src/broadcast/`（AudioRing / RenderEngine / PlayoutEngine / Mixer / ScheduleAdapter / BroadcastRunner / BroadcastBridge）。
- 被控端只显示不播放：`BroadcastBridge` 懒启动；`STE_BROADCAST_SCHEDULE` / `STE_BROADCAST_AUTOSTART` 仅联调。
- 呈现：播放/进度/媒体一律上灵动岛收起胶囊；主界面只留配置与展示。
- 歌词：`LrcParser` + `LyricOverlay` + `Stelarith-shared-qml/island/LyricCard.qml`，主动弹出、非岛面板。
- 插件数据：`src/plugin/plugin_data.*`（纯逻辑）+ `plugin_data_hub.*`（QML 单例）+ `pluginhost_data.cpp`（WS 入口）。

## 5. 门禁（开工前/提交前）

```powershell
# 版本真源（全局单轨；根 VERSION → 6 处副本）
node scripts/version.mjs check
node scripts/version.mjs sync

# 仓库体检（版本/渠道/门禁/工作区/重复/线上；只读）
node scripts/maintain.mjs --gates
node scripts/maintain.mjs --duplicates --online

# 共享 QML 侧 15 件（规模/上帝类、动作清单、文案、契约、岛形态、QML 结构…）
Get-ChildItem Stelarith-shared-qml/scripts/test-*.mjs | ForEach-Object { node $_.FullName }

node Stelarith-control-qt/scripts/check-main-size.mjs       # main.cpp 只降不升
python Stelarith-control-qt/scripts/_build_agent.py         # 构建
python Stelarith-control-qt/scripts/_agent_ui_probe.py      # UI 探针
```

文件规模台账：`Stelarith-shared-qml/scripts/fixtures/oversize-legacy.json`（2026-11-25 重建，59 项，只留一行动作）。
历史长文：`ai-docs/archive/oversize-history-2026-11-25.json`。
2026-11-25 实测：15 件全绿；`check-main-size` PASS（4399/4399）；构建 RC=0；UI 探针 113 PASS / 2 存量 FAIL。

## 6. 目录卫生

- 源树只放源文件；`build/`、`build-*`、`dist/`、探针产物一律不入库、不放根目录。
- 一次性脚本进 `scripts/archive/` 或 `scripts/probes/`，文件头写「用途 / 日期 / 何时可删」。
- 历史文档进 `ai-docs/archive/`，文件头标 `ARCHIVED` 与原裁决日期；现行文档不得引用归档里的旧口径。
- 根目录只允许：`.gitignore`、`AGENTS.md`、`PROJECT_MAP.md` 和明确的密钥文件（不入库）。
