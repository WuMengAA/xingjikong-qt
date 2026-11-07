# 归档：ClassIsland 插件内接被控端、拆除四条独立云端通信（v1.5.0.0）

- 日期：2026-10-17
- 工程：`D:\Stelarith\_pkg-good\ext\stelarith-classisland-plugin`（`school-multimedia-control` 仓的 worktree）
- 提交：`e433c23`（分支 `wip/classisland-plugin-inline-link-20261017`，22 文件，+652 / −2487）
- 触发：用户拍板「插件端简单实现，重构，不要 agent 独立程序，不然坏了整体框架；classisland 仅作为被控端『插件-软件联动』的一部分」

## 1. 架构裁决（本轮的全部依据）

| 项 | 裁决 |
|---|---|
| 云端通信持有者 | **只有被控端**。插件零直连云端 |
| 插件形态 | 宿主内 C# 插件（跑在 ClassIsland 进程里），不新增/不依赖独立 agent 程序 |
| 对外通道 | **唯一一条**：连被控端插件宿主 `ws://127.0.0.1:26789`（`STE_PLUGIN_PORT` 可覆盖） |
| 协议 | 与被控端 `src/plugin/StelarithPluginSDK.h` 逐字对齐：`hello(manifest)` → `welcome` → `register(actions)` → `action`/`result` |
| 课表联动 | 资源由被控端经 `classisland_apply_profile` action 带完整载荷下发，事件只作日志观察 |

## 2. 删除的文件（8 个，全部随提交移除，可用 `git show 4c4ea56^:<path>` 恢复）

| 文件 | 原职责 | 删除理由 |
|---|---|---|
| `StelarithSyncService.cs` | 定时拉云端资源 | 独立云端通信① |
| `StelarithCommandPollerService.cs` | 轮询云端命令 | 独立云端通信② |
| `StelarithStatusReporter.cs` | 向云端上报心跳状态 | 独立云端通信③ |
| `StelarithMessageFeed.cs`（旧实现） | 拉云端消息 | 独立云端通信④（同名新文件为纯本地快照，见 §3） |
| `StelarithCommandHost.cs` / `StelarithCommandHandler.cs` | 本地命令通道（旧切班/指令入口） | 远程切班已于 v1.4.0.0 拆除，通道随之退场 |
| `AgentClient.cs` / `OSActions.cs` | 旧 agent 协议客户端与 OS 动作 | 被 `StelarithAgentLink` 取代 |
| `StelarithSyncState.cs` | 上述通信的配置模型 | 随 SyncService 一并退场 |

## 3. 新增文件（2 个）

| 文件 | 行数 | 职责 | 与旧实现的行为差异 |
|---|---|---|---|
| `StelarithAgentLink.cs` | 427 | 唯一对外通道。`ClientWebSocket` 连 `ws://127.0.0.1:26789`，3 秒重连 + 面板手动重连（`RequestReconnect`）；认领 4 个 action：`classisland_apply_profile` / `classisland_notify` / `classisland_message` / `classisland_set_module`；result 回帧走**收到 action 的同一连接**（串行、无队列） | 旧实现四条通信各拉各的；现在所有入站指令只有 dispatch 一条路，且云端→插件的时延取决于被控端同步等回帧（5s 超时在宿主侧） |
| `StelarithSyncOptions.cs` | 60 | 重建的精简配置模型（NotificationSourceName / VoiceHubBase / VoiceHubKey / SongboardRefreshSeconds） | 原定义随 `StelarithSyncState.cs` 被删导致 CS0246，按"仍被引用的字段"重建，不做兼容层 |

## 4. 修改的既有文件（12 个）

| 文件 | 改了什么 | 为什么 |
|---|---|---|
| `StelarithControlPlugin.cs` | Initialize 只注册 `StelarithAgentLink` + `StelarithPanelService`；删 `StelarithTask`/`StelarithDispatch` 与快捷操作入口 | 宿主启动序列只留一条链路，异常吞掉不连累宿主 |
| `StelarithModules.cs` | 模块清单 8 → 4（link / writeback / notification / message_feed）；删 `ApplyFromTask` | 模块只描述仍真实存在的能力 |
| `StelarithPanelSettingsPage.cs` | 状态卡改读 `StelarithAgentLink.Last` / 课表快照 / 写回结果；删 `Run(action)`、`StelarithStatusBridge`、BuildSwitchRow；按钮改「重连被控端」「打开网页面板」「在岛内弹出最近一条」「刷新本页」 | 面板反映真实链路，不再有"点了没反应"的按钮 |
| `StelarithMessageFeed.cs`（新实现） | 重写为纯本地 `Store(JsonElement)` + `Last` 快照 | 不再有云端消息源，只存被控端下发的内容 |
| `StelarithLessonBridge.cs` | 反射解析宿主 `ILessonsService` 采集课表状态，**只做本地展示，不再上报** | 上报是被控端的事 |
| `StelarithSongBoard.cs` | 拆掉 CIMS 资源拉取分支，保留 VoiceHub 直连 | 点歌站是本地能力，不走云端 |
| `StelarithIslandComponents.cs` | 去掉 `opt.ClientUid` 引用；状态条文案改「来源：点歌站」 | ClientUid 随配置模型退场 |
| `StelarithBranding.cs` | 补 `PluginVersion()`、`using System.Linq` | manifest 版本要能程序化读取 |
| `StelarithMessagePage.cs` / `StelarithPanelService.cs` | 改读本地快照 | 同上 |
| `StelarithControlPlugin.csproj` | Version 1.4.0.0 → 1.5.0.0 | 版本三处同步铁律 |
| `manifest.yml` | version 1.4.0.0 → 1.5.0.0 | 同上 |

> 版本三处同步：csproj ↔ manifest.yml ↔ 部署产物，已核对。

## 5. 验证证据（命令 + 数字 + 结论）

| # | 证据 | 命令/来源 | 结果 |
|---|---|---|---|
| 1 | 编译 | `dotnet build -c Release` | **0 警告 0 错误**，`StelarithControlPlugin.dll` 112,640 字节 |
| 2 | 现网备份 | 部署前 cp | `StelarithControlPlugin.dll.bak-before-v150`（228,864）+ `manifest.yml.bak-before-v150` |
| 3 | 部署字节核对 | md5sum | 部署件与构建件一致 `f76b3a5f35199df4ecce90d49f9b6527` |
| 4 | 宿主加载 | `D:/Classlsland/data/Logs/log-2026-10-17-20-30-20-1.log` 第 2 行 | `此次会话已加载插件: …StelarithControlPlugin(StelarithControlPlugin,1.5.0.0)…` |
| 5 | 托盘入口 | 同上日志 86–87 行 | 两个菜单入口注入成功 |
| 6 | 连上被控端 | `D:/Classlsland/app-2.1.0.1-0/ste-link-diag.log` | `20:30:21.975 connected: ws://127.0.0.1:26789` / `20:30:21.991 welcome ok, agent=0.6.44` |
| 7 | action 注册 | 被控端 `agent-qt.log` | `[plugin] 插件接入：classisland-bridge v1.5.0.0（作者 Stelarith，授予 island,notify,settings）` |
| 8 | 断线自愈 | ste-link-diag.log | 20:37–20:38 被控端重启期间 5 次重连失败后，`20:38:06.082 connected` 恢复 |
| 9 | **dispatch 闭环** | 云端 `POST /api/instructions`（uid=N7-20091211, action=classisland_notify）→ 三端日志 | 20:44:35 云端 `已下发指令` → 20:44:36 插件 diag `action: classisland_notify` → 宿主日志「处理通知请求…联动闭环验证」+ 涟漪特效 → 被控端日志 `📤 回执 id=4589 result=done` |
| 10 | 对照实验 | 同链路发 `ping` | 同样执行 + 回执 done（证明 #9 不是插件特例，是通用链路） |
| 11 | 云端 receipt 代码 | 隔离实例（端口 8095，dev 令牌，队列库指到 /tmp）跑 `tests/regression-confirm-receipt.cjs` | **8/8 通过**（证明云端回执处理代码无误） |

### #9/#10 的一个传输层瑕疵（与插件无关，如实记账）

- 现象：两条 `result=done` 回执在 agent→云端路上**丢失**；12:56:49 被控端重连后，云端补发（replayPending）这 2 条，被控端按"重复下发保护"回 `skipped`（被云端规范记 `failed`，error=本机已执行过该指令），12:56:57 到达，指令队列随后清零（0 条待回执）。
- 定位：出问题的 12:38–12:56 那条 socket 上，**二进制帧全程通畅、文本帧（回执/心跳）全部不到**；`ping` 同样中招 ⇒ 与 ClassIsland 插件无关。疑似 cloudflared 隧道单连接退化，根因未定位。
- 副作用（顺带发现，**只报不做**）：云端 sweeper 以 `lastSeen` 判僵死，而 `addFrame`（二进制帧）也刷新 `lastSeen` ⇒ "文本通道死、二进制帧活"的设备会**永远显示在线**（本次持续 18 分钟）。修不修、什么时候修，等点单。

## 6. 明确声明：没有验证的部分

- `classisland_apply_profile`（课表写档案）**未实测**——需要真实课表资源载荷（ClassPlans/TimeLayouts/Subjects）才能验。
- `classisland_message` / `classisland_set_module` **未实测**——只走了代码路径审查。
- 插件设置页/消息页 UI **未人工点验**（按钮、状态卡只做了代码级核对）。
- 本批改动**未 push**（分支 `wip/classisland-plugin-inline-link-20261017` 留在本地；origin 是 `git@github.com:WuMengAA/CIMS-Next.git`）。
- 测试期间在真实宿主上真的弹了一条通知（20:44:36，"联动闭环验证"）——这是"试试"的必然结果，不是事故。
- 探针临时目录已清理（`C:\Users\Administrator\.workbuddy\_probe\DispatchProbe`），隔离云端实例（8095）已kill，端口已释放。

## 7. 同工作树的他人工作线（未触碰）

`_pkg-good` 是 `school-multimedia-control` 的 worktree，仓里另有**未暂存**的并行工作线改动，本次一律没碰、没提交：

- `admin-console/src/index.html`、`admin-console/src/styles.css`
- `ext/stelarith-classroom-deploy/build-package.ps1`、`payload/scripts/lib-common.ps1`、`payload/scripts/preflight.ps1`、`payload/scripts/upgrade.ps1`

提交只用显式路径清单（22 个文件，全部位于 `ext/stelarith-classisland-plugin/` 内），未用 `git add -A`。
