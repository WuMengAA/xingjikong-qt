# 星集控 · 项目 Wiki

> 本文件由 `node scripts/gen-wiki.mjs` 生成（2026/12/16 08:27:42），**不要手改**；
> 改代码/改 `docs/wiki/facts.json` 后重跑。面向人类与 AI 同一份事实。

> **这是「数据快照」，不是读物。** 要读的文档（总览 / 安装 / 架构 / 开发 / 发版 / 排障）在官网 `/docs`，
> 源文件 `Stelarith-website/stelarith/content/docs/08~13-星集控*.md`。

- 当前版本：**0.7.9.4-release**（四段 `大版.中版.小版.补丁`，真源 `VERSION`）
- 工程铁律：`AGENTS.md`；模块职责：见下表；命令：见「构建与门禁」

## 部件

| 目录 | 是什么 | HEAD | 未提交 | 源码行数 | 构成 |
|---|---|---|---|---|---|
| `Stelarith-control-qt` | 被控端（教室机 / 广播机） | `2712aea` | 1 | 479082 | .qml 1121 · .cpp 622 · .h 332 · .js 43 |
| `Stelarith-viewer-qt` | 管理端（老师机 / 运维） | `b48b865` | 108 | 114718 | .qml 650 · .cpp 81 · .h 42 · .js 18 |
| `Stelarith-cloud` | 云端中转 + 注册 + 指令 | `4501fd6` | 41 | 40931 | .mjs 130 · .js 78 |
| `Stelarith-admin-server` | 站点 API（账号 / 计划） | `根仓内` |  | 5097 | .js 31 · .mjs 14 |
| `Stelarith-shared-qml` | 共享 QML（灵动岛 / 基座 / 门禁） | `根仓内` |  | 31661 | .qml 217 · .mjs 19 · .js 17 |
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
| `island/` | 59 | 13396 |
| `ui/` | 73 | 11676 |
| `schedule/` | 51 | 10850 |
| `media/` | 65 | 8163 |
| `core/` | 22 | 4644 |
| `plugin/` | 22 | 3960 |
| `automation/` | 19 | 3719 |
| `action/` | 16 | 3628 |
| `ota/` | 19 | 3561 |
| `noise/` | 35 | 3126 |
| `domain/` | 18 | 2980 |
| `system/` | 19 | 2672 |
| `notify/` | 19 | 2628 |
| `localapi/` | 16 | 2360 |
| `policy/` | 13 | 2106 |
| `broadcast/` | 11 | 2095 |
| `voicehub/` | 14 | 1961 |
| `modules/` | 6 | 1631 |
| `capture/` | 6 | 1544 |
| `remote/` | 15 | 1450 |
| `oobe/` | 9 | 1210 |
| `annotate/` | 3 | 1069 |
| `ppt/` | 4 | 834 |
| `tts/` | 6 | 670 |
| `p3log/` | 6 | 664 |
| `feedback/` | 5 | 564 |
| `filesearch/` | 4 | 506 |
| `config/` | 4 | 469 |
| `terminal/` | 2 | 469 |
| `wire/` | 4 | 394 |
| `share/` | 4 | 363 |
| `lottery/` | 4 | 327 |
| `core_shell/` | 8 | 269 |
| `device/` | 1 | 217 |
| `lyrics/` | 2 | 211 |
| `study_mode/` | 2 | 122 |
| `render/` | 2 | 117 |
| `app/` | 2 | 106 |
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
- docs/功能矩阵-2026-11-29.md
- docs/功能需求-Web控制台-2026-11-29.md
- docs/后台-统一控制台-选型架构-2026-11-29.md
- docs/备份节点-Ubuntu-2026-11-29.md
- docs/安装包隔离实装验证-2026-11-29.md
- docs/校区与设备-数据模型与API-v2-2026-11-28.md
- docs/校区与设备-规格增补-2026-11-28.md
- docs/桌面录屏-规格与实测-2026-11-28.md
- docs/视频流转发-压测报告-2026-11-27.md
- docs/通知组件化改造方案-2026-12-05.md
- docs/通知视觉基线-2026-12-05.md
- docs/项目全景-2026-11-29.md
- docs/风险与技术债-2026-11-29.md
- docs/验收-灵动岛动画-代码级-2026-11-28.md

## 最近提交

### Stelarith-control-qt

- `2712aea` 12-16 fix(widgets): 组件页开关集体消失、下拉文字发淡、倒计时描述叠字
- `61918ed` 12-16 版本：0.7.9.3-release -> 0.7.9.4-release（经 version-guard bump）
- `ce107ee` 12-16 灵动岛：收起条内容上限 1100 -> 屏宽可用值（1560 安全网 + 屏宽-16 夹取）
- `4cae527` 12-16 构建：图标资源 GLOB 加 CONFIGURE_DEPENDS，新增 svg 不再需要手动重跑 cmake
- `0eaeea7` 12-15 fix(security): 云端指令加来源守卫 + token 权限收紧 + 启动补触发上下课

### Stelarith-viewer-qt

- `b48b865` 12-16 版本：0.7.9.3-release -> 0.7.9.4-release（经 version-guard bump）
- `fcdf47a` 12-15 chore(qml): 下线 arclab 演示组件（arc 实验已废，无残留引用）
- `46fa8e2` 12-15 chore(release): 版本 0.7.9.3-release（四段体系）
- `7d5cef6` 12-15 chore(release): 版本 0.8.0-release
- `6ea06de` 12-15 fix(qml): 登录页「发通知」→「广播通知」，过文案门禁

### Stelarith-cloud

- `4501fd6` 12-16 版本：0.7.9.3-release -> 0.7.9.4-release（经 version-guard bump）
- `cd3fbe6` 12-15 fix(perms): 判权补租户，堵住跨校同码班的放行口子
- `ddbf016` 12-15 feat(roles): 角色字典收敛为单一真源，并加门禁
- `d711fb3` 12-15 fix(share,admin): 分享 token 提到 128 bit + 落地页限流；重启失败不再回 ok
- `f6b5417` 12-15 chore(release): 版本 0.7.9.3-release（四段体系）

### (根仓)

- `e8b5cde` 12-16 release: 0.7.9.4-release（VERSION/版本日志/Release 正文；control 2712aea 组件页修复 + 岛宽，viewer/cloud 版本号）
- `8fb6e3f` 12-16 fix(wiki): --check 抹平 generatedAt 后比内容
- `d937f00` 12-16 docs(agents): 门户 8101 常驻与文档同步口径
- `005aac2` 12-16 docs(agents): 分清 官网=Vue 门户 与 站点线 SvelteKit 8090
- `33dd1cb` 12-16 docs(agents): 划清 www/VPS 边界 - 官网口径只有本机 8090
