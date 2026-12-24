# 星集控 · 项目 Wiki

> 本文件由 `node scripts/gen-wiki.mjs` 生成（2026/12/24 20:43:47），**不要手改**；
> 改代码/改 `docs/wiki/facts.json` 后重跑。面向人类与 AI 同一份事实。

> **这是「数据快照」，不是读物。** 要读的文档（总览 / 安装 / 架构 / 开发 / 发版 / 排障）在官网 `/docs`，
> 源文件 `Stelarith-website/stelarith/content/docs/08~13-星集控*.md`。

- 当前版本：**0.7.12.2-release**（四段 `大版.中版.小版.补丁`，真源 `VERSION`）
- 工程铁律：`AGENTS.md`；模块职责：见下表；命令：见「构建与门禁」

## 部件

| 目录 | 是什么 | HEAD | 未提交 | 源码行数 | 构成 |
|---|---|---|---|---|---|
| `Stelarith-control-qt` | 被控端（教室机 / 广播机） | `edb9d65` | 170 | 149407 | .cpp 481 · .h 363 · .qml 28 · .mjs 12 |
| `Stelarith-viewer-qt` | 管理端（老师机 / 运维） | `875be34` | 42 | 117311 | .qml 669 · .cpp 89 · .h 49 · .js 21 |
| `Stelarith-cloud` | 云端中转 + 注册 + 指令 | `75bcbad` | 14 | 42522 | .mjs 133 · .js 93 |
| `Stelarith-admin-server` | 站点 API（账号 / 计划） | `根仓内` |  | 5097 | .js 31 · .mjs 14 |
| `Stelarith-shared-qml` | 共享 QML（灵动岛 / 基座 / 门禁） | `根仓内` |  | 31681 | .qml 230 · .mjs 19 · .js 18 |
| `ui/qtshadcn` | QML 组件库（shadcn 体系） | `根仓内` |  | 27110 | .qml 184 · .cpp 14 · .h 4 |

## 关键路径与地址

| 项 | 值 | 说明 |
|---|---|---|
| 版本真源 | `VERSION` | 四段 大版.中版.小版.补丁 + -dev/-rc.N/-release |
| 被控端入口 | `Stelarith-control-qt/src/main.cpp` | 只做装配，行数只降不升 |
| 面板（唯一实现） | `Qt Widgets + ElaWidgetTools-Plus` | qml/shell 已删，不许恢复 |
| 灵动岛真源 | `Stelarith-shared-qml/island/` | 两端同源，构建期拷入 |
| UI 令牌 | `Stelarith-shared-qml/ui/theme/Theme.qml` | 唯一令牌文件 |
| 本地 API | `http://127.0.0.1:8080/v1/tools/call` | 头 X-Local-Api-Token；token 在 %LOCALAPPDATA%\xingjikong\localapi.token |
| 云端域名 | `https://control.245959623.xyz` | 管理台 /admin、组织 /org |
| GitHub 仓库 | `WuMengAA/xingjikong-qt` | 唯一分发通道；代理 gh.245959623.xyz |
| 安装包 | `Stelarith-control-qt/dist/stelarith-agent-setup-<VER>.exe` | Inno installer.iss，升级靠 [InstallDelete] 清 {app}\qml |

## 端口

| 端口 | 用途 |
|---|---|
| 8788 | 云端 WS 中转 / 设备注册 / 指令 |
| 8090 | 官网与站点 |
| 8080 | 被控端本地 API（只绑回环） |

## 构建与门禁

```powershell
pwsh -NoProfile -File scripts/build-control.ps1        # 被控端构建：顺带同步 shared-qml 进 build/qml 并跑 parity，结尾必须 BUILD OK
python Stelarith-viewer-qt/scripts/_build_viewer.py    # 管理端构建
python -X utf8 scripts/publish-release.py --dry-run    # 发版预演；去掉 --dry-run 才真传
node scripts/version.mjs check                         # 六处版本副本一致性
node scripts/version-guard.mjs status                  # 版本锁 / 今日改号记录
node scripts/test-version-naming.mjs                   # 版本命名与比较回归
node scripts/gen-wiki.mjs                              # 重新生成本 wiki
node Stelarith-shared-qml/scripts/test-action-manifest.mjs
node Stelarith-shared-qml/scripts/test-agent-qml-deps.mjs
node Stelarith-shared-qml/scripts/test-change-contract.mjs
node Stelarith-shared-qml/scripts/test-file-size.mjs
node Stelarith-shared-qml/scripts/test-island-forms.mjs
node Stelarith-shared-qml/scripts/test-island-metrics.mjs
node Stelarith-shared-qml/scripts/test-island-tasks.mjs
node Stelarith-shared-qml/scripts/test-manifest-scope.mjs
node Stelarith-shared-qml/scripts/test-module-registry.mjs
node Stelarith-shared-qml/scripts/test-plugin-island-gate.mjs
node Stelarith-shared-qml/scripts/test-plugin-ui-gate.mjs
node Stelarith-shared-qml/scripts/test-qml-no-network.mjs
node Stelarith-shared-qml/scripts/test-qml-structural.mjs
node Stelarith-shared-qml/scripts/test-ui-contract.mjs
node Stelarith-shared-qml/scripts/test-ui-terms.mjs
```

门禁红了先修或拆债，不许放宽判定、不许 `--update-whitelist` 洗白。

## 被控端领域模块（按源码行数）

| 目录 | 文件 | 行数 |
|---|---|---|
| `ui/` | 102 | 17179 |
| `island/` | 67 | 14251 |
| `schedule/` | 56 | 10868 |
| `media/` | 65 | 8163 |
| `core/` | 23 | 5244 |
| `plugin/` | 31 | 5233 |
| `ota/` | 27 | 4989 |
| `automation/` | 20 | 3761 |
| `action/` | 16 | 3633 |
| `noise/` | 35 | 3126 |
| `domain/` | 18 | 2980 |
| `notify/` | 21 | 2833 |
| `system/` | 19 | 2672 |
| `localapi/` | 16 | 2493 |
| `policy/` | 13 | 2106 |
| `broadcast/` | 11 | 2095 |
| `voicehub/` | 14 | 1961 |
| `oobe/` | 11 | 1883 |
| `modules/` | 6 | 1704 |
| `capture/` | 6 | 1544 |
| `remote/` | 15 | 1450 |
| `annotate/` | 3 | 1069 |
| `ppt/` | 4 | 834 |
| `p3log/` | 6 | 772 |
| `tts/` | 6 | 671 |
| `feedback/` | 5 | 565 |
| `filesearch/` | 4 | 506 |
| `config/` | 4 | 469 |
| `terminal/` | 2 | 469 |
| `wire/` | 4 | 394 |
| `share/` | 4 | 363 |
| `weather/` | 2 | 342 |
| `lottery/` | 4 | 327 |
| `countdown/` | 2 | 326 |
| `core_shell/` | 8 | 269 |
| `device/` | 1 | 217 |
| `lyrics/` | 2 | 211 |
| `content/` | 2 | 193 |
| `study_mode/` | 2 | 122 |
| `app/` | 2 | 106 |
| `render/` | 2 | 103 |
| `upload/` | 2 | 67 |

## 已知技术债

- 文件规模台账：**57** 项（`Stelarith-shared-qml/scripts/fixtures/oversize-legacy.json`，2026-11-25）
- P1 优先：`Stelarith-cloud/src/index.js`、`Stelarith-cloud/src/registry.js`、`Stelarith-control-qt/src/agent_ui.h`、`Stelarith-control-qt/src/island/island.cpp`、`Stelarith-control-qt/src/island/island.h`、`Stelarith-control-qt/src/main.cpp`、`Stelarith-control-qt/src/schedule/timetable_hub.h`、`Stelarith-shared-qml/island/IslandRoot.qml`
- 台账只许变短：拆完一项删一项。

## 文档索引

### AGENTS.md（工程铁律）

- 0. 一句话
- 1. 分工表（谁管哪条线）
- 2. 铁律（违反即事故）
- 3. 交接机制
- 4. 共享触达点（改这些之前必须打招呼）
- 5. 发现冲突怎么办
- 6. 当前状态放哪（**本文件不存状态**）
- 7. 快速自检（开工前 30 秒）
- 8. 已知冲突登记（发现即登记，不自动处置）
- 9. 全局 UI 构建红线（2026-10-22 立 · 用户点单「全局统一」）
- 10. 工程架构红线（2026-10-22 立 · 用户点单《全局统一设计规范》）
- 11. 工程卫生与对话风格（2026-11-25 立）
- 12. 管理端 / 被控端边界（2026-11-27 立 · 用户点单"怕把管理端和被控端混淆"）
- 13. 版本控制体系（2026-12-03 立 · 用户点单「两个智能体都能看、严格限制增长、改号前通知」）

### 现行文档

- PROJECT_MAP.md
- docs/h264-码率下调-交接单-2026-11-27.md
- docs/releases/
- docs/wiki/facts.json
- docs/今日交付-2026-11-29.md
- docs/体系架构-开放内容与多校隔离-2026-12-20.md
- docs/功能矩阵-2026-11-29.md
- docs/功能需求-Web控制台-2026-11-29.md
- docs/后台-统一控制台-选型架构-2026-11-29.md
- docs/备份节点-Ubuntu-2026-11-29.md
- docs/安装包隔离实装验证-2026-11-29.md
- docs/插件生态-设计方案-2026-12-17.md
- docs/更新与维护.md
- docs/校区与设备-数据模型与API-v2-2026-11-28.md
- docs/校区与设备-规格增补-2026-11-28.md
- docs/桌面录屏-规格与实测-2026-11-28.md
- docs/视频流转发-压测报告-2026-11-27.md
- docs/通知组件化改造方案-2026-12-05.md
- docs/通知视觉基线-2026-12-05.md
- docs/需求回收台账-2026-12-20.md
- docs/项目全景-2026-11-29.md
- docs/风险与技术债-2026-11-29.md
- docs/验收-灵动岛动画-代码级-2026-11-28.md

## 最近提交

### Stelarith-control-qt

- `edb9d65` 12-24 feat(countdown): 增加无边框置顶悬浮倒计时窗口
- `1e42d2a` 12-24 feat(countdown): 扩展倒计时时长输入与显示（天/小时/分/秒、冒号格式）
- `063ff4d` 12-23 chore(release): 版本号 0.7.12.2-release
- `687d492` 12-23 feat(weather): 灵动岛天气组件与面板天气页（Open-Meteo 实况）
- `ccb26b2` 12-22 fix(agent): 工具箱浮层倒计时控件收窄分行 + ui.shoot 支持按窗口标题抓图

### Stelarith-viewer-qt

- `875be34` 12-23 fix(viewer): 手机端 APK 打包适配四段版本与 AGP9
- `e3abee3` 12-23 chore(release): 版本号 0.7.12.2-release
- `1866062` 12-21 chore(release): 版本号 0.7.12.1-release
- `ecad9b2` 12-21 chore(release): 版本号 0.7.12.0-release
- `034ae8d` 12-20 fix(viewer): 管理端安装器由 NSIS 迁到 Inno Setup

### Stelarith-cloud

- `75bcbad` 12-23 chore(ota): 登记 0.7.12.2-release 发布构建与增量补丁
- `fd37694` 12-23 feat(weather): 天气推送脚本扩展温度/体感/湿度/风/地点字段
- `eada4ff` 12-23 chore(ota): 登记 0.7.12.1-release 发布构建与增量补丁
- `7baf717` 12-21 chore(release): 版本号 0.7.12.1-release
- `82a736e` 12-21 chore(ota): 登记 0.7.12.0-release 发布构建

### (根仓)

- `81c9793` 12-24 feat(island): 倒计时面支持多天显示
- `5edad2f` 12-23 release: 0.7.12.2 三端收口（管理端安装包 + 手机端 APK）
- `2e187d5` 12-23 wiki: 重生成快照（gh-daily 自检 2026-12-23）
- `35fcdea` 12-23 chore(release): 0.7.12.2-release 发布记录、版本号与三仓指针
- `bd5ae53` 12-23 feat(weather): 灵动岛天气组件 QML 与子仓指针（天气组件+面板天气页）
