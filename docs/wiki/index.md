# 星集控 · 项目 Wiki

> 本文件由 `node scripts/gen-wiki.mjs` 生成（2026/12/30 20:49:58），**不要手改**；
> 改代码/改 `docs/wiki/facts.json` 后重跑。面向人类与 AI 同一份事实。

> **这是「数据快照」，不是读物。** 要读的文档（总览 / 安装 / 架构 / 开发 / 发版 / 排障）在官网 `/docs`，
> 源文件 `Stelarith-website/stelarith/content/docs/08~13-星集控*.md`。

- 当前版本：**0.8.7-rc.1.20261230.155745**（四段 `大版.中版.小版.补丁`，真源 `VERSION`）
- 工程铁律：`AGENTS.md`；模块职责：见下表；命令：见「构建与门禁」

## 部件

| 目录 | 是什么 | HEAD | 未提交 | 源码行数 | 构成 |
|---|---|---|---|---|---|
| `Stelarith-control-qt` | 被控端（教室机 / 广播机） | `8534075` | 416 | 176471 | .cpp 535 · .h 415 · .qml 28 · .iss 13 |
| `Stelarith-viewer-qt` | 管理端（老师机 / 运维） | `c223dd3` | 71 | 123998 | .qml 670 · .cpp 105 · .h 61 · .js 21 |
| `Stelarith-cloud` | 云端中转 + 注册 + 指令 | `ed3bc3d` | 44 | 44353 | .mjs 136 · .js 99 |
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
| `ui/` | 135 | 25233 |
| `island/` | 74 | 16757 |
| `schedule/` | 56 | 10989 |
| `plugin/` | 56 | 10496 |
| `media/` | 69 | 8797 |
| `core/` | 25 | 5850 |
| `ota/` | 27 | 5293 |
| `automation/` | 20 | 3761 |
| `action/` | 16 | 3647 |
| `domain/` | 22 | 3382 |
| `broadcast/` | 17 | 3338 |
| `system/` | 23 | 3232 |
| `noise/` | 35 | 3128 |
| `notify/` | 21 | 2858 |
| `localapi/` | 16 | 2546 |
| `policy/` | 13 | 2132 |
| `core_shell/` | 16 | 2045 |
| `voicehub/` | 14 | 1961 |
| `oobe/` | 11 | 1898 |
| `modules/` | 6 | 1704 |
| `capture/` | 6 | 1544 |
| `remote/` | 15 | 1482 |
| `annotate/` | 3 | 1069 |
| `devtools/` | 10 | 853 |
| `ppt/` | 4 | 834 |
| `tts/` | 6 | 785 |
| `p3log/` | 6 | 773 |
| `feedback/` | 5 | 565 |
| `filesearch/` | 4 | 506 |
| `weather/` | 2 | 504 |
| `config/` | 4 | 469 |
| `terminal/` | 2 | 469 |
| `wire/` | 4 | 394 |
| `share/` | 4 | 388 |
| `lottery/` | 4 | 327 |
| `countdown/` | 2 | 326 |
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
- docs/0.8.0-升级内容-2026-12-25.md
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
- docs/插件宿主-换新方案-2026-12-26.md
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

- `8534075` 12-30 fix(broadcast): 广播站界面按 Ela/Fluent 组件整改并收口数据展示
- `e81532b` 12-28 fix(broadcast): 补齐真实 VoiceHub 数据边界与广播社真链验证
- `4206103` 12-28 fix(broadcast): 真实数据与慢网边界适配（超长文本省略/加载态/空态）
- `7fea066` 12-28 feat(broadcast): 广播站 v0.3 主面板嵌入 + 界面重做 + 灵动岛同步桥
- `5134ccb` 12-28 feat(broadcast): 广播站 v0.2 真实播控与广播社按日重排

### Stelarith-viewer-qt

- `c223dd3` 12-29 fix(viewer/android): 轮询画面时效显示与 Android 应用图标（#00005）
- `99adad8` 12-27 feat(viewer/ela): 接入多校区组织 —— 主页按校区分组班级、通知可按校区/任一班发送
- `c575640` 12-27 feat(viewer/ela): 拉平旧 QML 四块能力（设置10类 / 通知目标模板预览 / 主页班级与告警 / 软件模块）
- `0ecbde1` 12-26 chore(version): 对齐 0.7.12.5-dev
- `01599c6` 12-26 chore(version): 0.7.12.4-dev

### Stelarith-cloud

- `ed3bc3d` 12-30 fix(ota): 更新历史与补丁按渠道标记/过滤，纠正 rc 误标 dev
- `3a8a27c` 12-26 feat(plugin): 小游戏 ENDFIELD 音游 1.2.7 转正上架插件市场
- `cb7ee36` 12-26 chore(ota): 记录 0.7.12.5-dev 本地 OTA 清单（公网 Ubuntu 离线未同步）
- `ea94252` 12-26 chore(version): 对齐 0.7.12.5-dev
- `3a38d3e` 12-26 chore(ota): 登记 0.7.12.4-dev dev 清单（公网待 Ubuntu 上线后同步）

### (根仓)

- `288f60e` 12-30 chore(release): 0.8.7-dev10 更新渠道隔离修复
- `54946db` 12-29 wiki: 重生成快照（gh-daily 自检 2026-12-29）
- `f57600d` 12-28 wiki: 重生成快照（gh-daily 自检 2026-12-28）
- `f1e48ab` 12-28 feat(broadcast): 星集控广播站插件 v0.3.0（主面板页 + 灵动岛同步 + 界面重做）
- `e7c23a4` 12-28 feat(broadcast): 星集控广播站插件 v0.2.0（真实播控 + 广播社按日重排）
