# 归档：cloud-ws CIMS 课表供给 + ClassIsland 插件三处回归修复（2026-10-17）

- 日期：2026-10-17 22:00–23:00
- 触发：用户点单「从CIMS拉取课表和时间表，在cloud-ws中恢复CIMS相关内容重构实现」
- 提交：
  - cloud-ws `c6ebdac`（master，2 文件 +387/−1）
  - 插件 `f4deb50`（分支 `wip/classisland-plugin-inline-link-20261017`，4 文件 +64/−4，版本 1.5.0.0→1.5.1.0）

## 1. 架构（本轮的全部依据）

ClassIsland 插件 v1.5.0.0 起零云端直连后，「课表从哪来」移到云端：

```
CIMS（客户端 API :8096，TenantMiddleware 认 Host: <slug>.<BaseDomain>）
   │  ① manifest 驱动拉取 ClassPlan/TimeLayout/Subjects（node:http 逐跳保 Host）
   ▼
cloud-ws src/cims.js（缓存 + 变化才下发 + 两级并发护栏）
   │  ② sendInstruction('classisland_apply_profile', {class_plan, time_layout, subjects})
   ▼
被控端 executeAction → PluginHost::dispatch（ws://127.0.0.1:26789）
   ▼
ClassIsland 插件 StelarithAgentLink → StelarithProfileWriter（按 GUID 合并 + SaveProfile）
   ▼
宿主档案 D:\Classlsland\data\Profiles\Default.json  →  result 回帧 → 云端回执
```

触发路径三条：**设备上线钩子**（register 后 fire-and-forget，不阻塞握手）、**周期同步**（300s）、**管理 API**（手动）。

## 2. 新增文件（1 个）

| 文件 | 行数 | 职责 |
|---|---|---|
| `Stelarith-cloud-ws/src/cims.js` | 342 | CIMS 客户端 + 缓存 + 下发。清单驱动拉取；`requestText` 用 node:http（**不用 fetch**：undici 把 host 当禁头剥掉，实测租户识别失败）；302 手动跟随（最多 5 跳）逐跳保 Host；`CIMS_UID_MAP` 双身份桥接；`syncDevice/syncAll`（正文比对判变化，幂等）；`onDeviceOnline`/`startCimsScheduler`/`cimsStatus` |

## 3. 修改的文件（6 个）

| 文件 | 改了什么 |
|---|---|
| `src/index.js` | import cims 模块；register 成功后 `cimsOnDeviceOnline(uid)`；`startCimsScheduler()`；`/api/admin/cims` 纳入 isAdminApi 鉴权面 + 3 个端点（status/pull/apply） |
| `.env`（**部署配置，被 gitignore，未入库**） | 新增 7 个 CIMS_* 键（见 §5） |
| 插件 `StelarithAgentLink.cs` | ① 构造注入 `StelarithServiceProviderBridge`（回归修复1）；② 成败判定改 `LastWriteSucceeded` 布尔（回归修复2）；③ 新增 20s 课表巡检循环（回归修复3） |
| 插件 `StelarithProfileWriter.cs` | 新增 `LastWriteSucceeded` 结构布尔（四种结果分支各自置位，「无变化」算达成） |
| 插件 `StelarithControlPlugin.csproj` / `manifest.yml` | 版本 1.5.0.0 → 1.5.1.0（三处同步铁律） |

## 4. 端点/接口对照

| 接口 | 性质 | 说明 |
|---|---|---|
| `GET /api/admin/cims/status` | 新增 | 配置（脱敏）+ 各设备缓存/最近同步 |
| `POST /api/admin/cims/pull` `{uid?}` | 新增 | 只拉取刷缓存，不下发 |
| `POST /api/admin/cims/apply` `{uid?}` | 新增 | 拉取并 force 下发；不带 uid = 全部在线设备 |
| 指令 `classisland_apply_profile` | **复用既有通道** | 被控端/插件侧零改动；插件 v1.4.0 起就认领该 action |
| CIMS `GET /api/v1/client/{uid}/manifest`、`/api/v1/client/{Type}?name=`、`/get?token=` | 消费（CIMS 既有 API） | 未改 CIMS 一行代码 |

## 5. 配置项（.env，代码默认全关）

| 键 | 本机取值 | 含义 |
|---|---|---|
| `CIMS_ENABLED` | true | 总开关（只管自动路径；管理 API 不受门控） |
| `CIMS_BASE_URL` | http://127.0.0.1:8096 | CIMS 客户端 API（生产改服务器可达地址） |
| `CIMS_BASE_DOMAIN` / `CIMS_SLUG` | localhost / demo-class | 租户识别 Host 头 |
| `CIMS_UID_MAP` | `{"N7-20091211":"lab-pc-001"}` | Stelarith uid → CIMS client_uid（两套身份：CIMS 按 ClientGuid 注册，agent 用主机名） |
| `CIMS_PULL_INTERVAL_SEC` | 300 | 周期同步（0=关） |
| `CIMS_AUTO_APPLY` | true | 有变化即下发 |
| `CIMS_TIMEOUT_MS` | 8000 | 单请求超时 |

## 6. 验证证据（命令 + 数字 + 结论）

| # | 证据 | 结果 |
|---|---|---|
| 1 | `node --check` + 模块级直跑（对活 CIMS） | 拉到 8班课表 6 计划/全校作息 3 套/全校科目 23 个；UID_MAP 生效 |
| 2 | 云端单测 `unit-ecodes.mjs` | 14/14 通过 |
| 3 | 隔离实例回归 `regression-confirm-receipt.cjs` | 8/8 通过（上一轮跑的，本轮未动回执路径） |
| 4 | **上线钩子全链**（云端重启→agent 重连→自动拉取+下发） | `22:53:26 SaveProfile() 已调用` / `WriteBack ok` → 云端 `14:53:32 result=done` → 队列 0 条 |
| 5 | **周期调度器** | `14:58:23.630` 准时 tick（启动后整 300s），`{total:2, applied:0, failed:0}`——无变化不动，幂等 |
| 6 | 管理 API 三端点 | status/pull/apply 全部 200，apply 返回 `{ok:true, applied:true}` |
| 7 | 宿主档案 GUID 比对 | CIMS 三类资源 GUID 与档案逐一命中（6/6、3/3、23/23） |
| 8 | 插件 1.5.1.0 装机 | 宿主日志 `StelarithControlPlugin(…,1.5.1.0)`；dll MD5 与构建件一致；manifest version 1.5.1.0 |

### 6.1 本轮抓出并修掉的插件三处静默回归（v1.5.0.0 重构后遗症）

| 回归 | 症状（实测） | 根因 | 修法 |
|---|---|---|---|
| 反射定位器供能断裂 | apply_profile 回执 failed「宿主档案尚未就绪」 | 桥是单例，只有 SyncService 构造注入顺带解析；删文件后没人解析 ⇒ ProviderService 五条定位路全废 | AgentLink 构造注入桥，成为唯一供能点 |
| 成败判定猜文案前缀 | **写回成功却报 failed**（error 里躺着"已写回…"） | `StartsWith("写回成功")` 永远匹配不上「已写回 …」 | 新增 `LastWriteSucceeded` 结构布尔 |
| 课表桥没了驱动器 | 设置页「课表联动」永远"尚未采集" | `Snapshot()` 纯被动，原驱动是 StatusReporter 心跳（已删） | AgentLink 加 20s 巡检循环 |

修复后实测：`LessonsService 命中: ClassIsland.Services.LessonsService`、写回 OK、回执 done。

## 7. ⚠️ 顺带发现（只报，未修）

**agent→云端回执在 cloudflared 隧道退化时整段丢失**（本轮第 3、4 次复现）：同一条 socket 上二进制帧（推流）全程通畅、文本帧（回执/心跳）延迟或丢失；累积推送数百 MB 后出现，agent 重连即恢复。判据：同 uid 帧事件流不断、回执却不到；agent 日志有「📤 回执 result=done」但云端无记录。本次每次最终都自愈（重连→补发→重复保护回执落账→队列清零），但「已完成却记 failed」的账会误导排障。**根因未定位（疑 cloudflared 单连接退化），修不修等点单。**（另：sweeper 用 lastSeen 判僵死而 addFrame 也刷 lastSeen ⇒ 文本死/二进制活的设备永远显示在线——上轮已报，仍待点单。）

## 8. 明确声明：没有验证的部分

- **TEST2**（另一台机器，老 agent 0.6.24-rc.7 无 PluginHost）每轮都收到一条 `未知指令：classisland_apply_profile` 的 failed 回执——预期内噪声；若嫌吵，需要设备级 opt-in（未做）。
- **生产拓扑未验**：本机 CIMS 与云端同机（127.0.0.1:8096）；CIMS 在服务器、agent 在教室机的真实分布下，`CIMS_BASE_URL` 与网络策略未验。
- **CIMS 侧零改动**：未绑定/未在 CIMS 注册的客户端会拿到租户默认资源（可能是「未绑定班级」空占位）——这是 CIMS 数据状态，不是故障；eval 用 UID_MAP 桥到已注册的 lab-pc-001。
- **插件 UI 未人工点验**：设置页「课表联动」行有数据了（LessonsService 命中），但面板人工点击验证未做。
- **未 push**：两个提交都在本地分支（插件 wip 分支 / cloud-ws master）。
- 期间重启过：云端 ×4（schtasks End+Run，看板 viewer 各见一次瞬断）、ClassIsland 宿主 ×3（换 dll 必需，均已备份：`Default.json.bak-before-cims-apply-20261017`、`StelarithControlPlugin.dll.bak-before-v150-profilefix`）。

---

# 续篇（2026-10-18 01:00–01:30）：管理面板接线 + 一次 agent 崩溃事故处置

## 9. 管理面板接入 CIMS 卡片（提交 `cb494bd`）

上一轮 API（`/api/admin/cims/*`）就绪但无界面，只能 curl——「已就绪未接线」。本轮补上：

- `src/admin.html`（+90/−1）：新增「CIMS 课表供给」卡片（拉取目标/周期/自动下发/uid 映射/最近全量同步摘要 + 设备表三类资源版本与字节数 + 行内单设备「同步」+ 全局「立即同步」「仅拉取」）；`loadCims()` 接入 `refreshAll()`；老云端无这些端点时卡片静默。
- 验证：内联 JS 语法检查通过；**DOM 桩运行时探针**（真令牌打真 API）——状态/目标/周期/映射/表格/按钮输出全部正确，含一次 pull 实调。浏览器实跑未做（agent-browser 首启卡死 28 分钟已杀；桩测已覆盖函数逻辑与 API 对接）。

## 10. ⚠️ 生产事故：agent 崩溃链 + 守卫被僵尸蒙瞎（01:54 恢复服务）

### 10.1 事件链（全部有事件日志/日志文件为证）

| 时刻 | 事件 |
|---|---|
| 23:03:4x | ClassIsland 宿主静默死亡（日志停在 MemoryWatchDog 23:03:36，无崩溃记录、无退出日志） |
| 00:24:08 | 系统时间同步事件 ×3（**不是**睡眠——已排除睡眠假设） |
| 00:54:52 | **生产 agent 崩溃**：Application Error，模块 Qt6Core.dll 6.12.0，异常 0xC0000005（访问冲突） |
| 00:56:05 | 一个**构建目录**的 agent（`D:\Stelarith\...\control-qt\build\`）被拉起，随即挂死（0 CPU、30 线程、零日志、不占端口） |
| 01:03:34 | 我用计划任务拉起生产 agent（25940），~90 秒后静默死亡（无崩溃事件、无退出日志） |
| 01:08:45 / 01:16:23 | 两个**来源不明**的生产 agent 启动（18100 活 3.5 分钟后 PluginHost 监听消失再死亡；31624 稳定至今） |
| 01:10:40 | 我重启 ClassIsland 宿主（16548） |
| 01:12:17 / 01:17:22 等 | 多次出现单例守卫拦下后**挂死**的僵尸实例（0 CPU、零日志） |

### 10.2 根因与设计缺陷（已定位的）

1. **守卫被同名僵尸蒙瞎**：`stelarith-agent-guard.bat` 按**进程名**（`findstr stelarith-agent-qt`）判断 agent 是否在跑。构建目录/挂死的同名实例活着 ⇒ 守卫永远不拉生产 agent。这是 00:56 生产 agent 崩了却没人拉的直接原因。
2. **单例守卫的退出路径会挂死**：第二个实例拿不到互斥体/文件锁时走 `QMessageBox::information`（模态），无人值守时永远挂住（0 CPU、零日志——日志行写在弹窗前但僵尸们连那行都没有，说明它们卡在更早处，此条存疑）。挂死的僵尸又喂给缺陷 1。
3. **agent 0.6.44 本身不稳**：近 8 小时 3 次崩溃（20:37、21:28、00:54，均 0xC0000005 Qt6Core）+ 2 次静默死亡。与 CIMS/插件改动无关（崩溃时无指令活动；未碰 agent 二进制）。

### 10.3 未定位

- **神秘启动者**：01:08:45、01:16:23 两次生产 agent 启动不在守卫网格（守卫确认 PT10M：:02:07/:12:07/:22:07…），也不在其它已知计划任务里（CIMS 守卫每分钟但只管 8096 且昨夜 19:27 后无动作；云端/网站看门狗只管自己端口；selfcheck-2h 每 2 小时）。已布 WMI 实时监视器（`.workbuddy/_probe/agent-launch-watch.ps1`，抓父/祖父进程链，跑到 01:32:41）。
- 25940/18100 的静默死亡原因（无 WER 事件、无退出日志）。
- 宿主 23:03 静默死亡原因。

### 10.4 当前状态（01:26）

- agent **31624** 健康：26789 监听 + 插件已连 + 云端在线 + CIMS 周期同步正常（17:18:26 tick，幂等不重复下发）。
- 云端/宿主/CIMS 全部正常；指令队列 0 条。
- 挂死僵尸已全部杀除（11740、22900、12236、9468）。

### 10.5 待用户裁决（未动）

1. 守卫按**路径**判断而非进程名（修 `stelarith-agent-guard.bat`）——部署线文件，等点单。
2. agent 0.6.44 崩溃根因（Qt6Core 0xC0000005）——需要符号/转储或并行线（他们正在构建 agent）协同。
3. 神秘启动者——监视器有结果后报。
