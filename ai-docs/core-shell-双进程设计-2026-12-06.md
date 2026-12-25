# core + shell 双进程设计稿（2026-12-06）

> **状态**：0.8.0 落地设计；2026-12-25 用户决定并入 0.8.0 一起实施。§6.2「不接启动路径 / 不跑构建」仅适用于 2026-12-06 当时的空骨架交付，后续按 §5 实施。
> 2026-12-25 复核：`src/main.cpp` 当前 456 行（门禁台账 457），§5 步 1 的 2,000 行门槛已满足；`src/core_shell/` 原有 8 个骨架文件，已落地 `IpcCodec` / `LocalSocketIpcChannel` / `InProcessIpcChannel` / `IpcTokenStore` 与 `CoreApp` / `ShellApp` 的 IPC 会话层（含握手指令超时、Shell 退避重连与重启 core 进程回调；独立单测 153 项、真实双进程联调 27 项通过），尚未接 `main.cpp` 启动路径与双目标 exe 装配。
> **关联**：`ai-docs/0.8.0-内容-2026-12-06.md` §3（双进程总览，本文是其展开）；AGENTS.md §0、§10.6、§10.8、§10.9、§12。
> **决策口径**：本文与 0.8.0 总览一致——IPC 倾向 QLocalSocket；消息只分「状态 / 指令 / 帧数据」三类；
> 单实例锁归 core 持有、shell 探测；分三步迁移，每步独立可回退。

---

## 1. 为什么拆

### 1.1 现状事实（2026-12-06 实测，非台账转述）

- `Stelarith-control-qt/src/main.cpp` **3,906 行**（台账登记 4,399），顶层定义约 112 个；
  已按域拆出 30+ 目录（`wire` / `ota` / `plugin` / `capture` / `island` / `policy` / `noise` /
  `tts` / `media` / `schedule` / `automation` / `remote` …），但**进程模型仍是单进程**。
- main.cpp 内职责引用密度（grep 计数）：`Island` 97、`PluginHost` 21、`notify` 39、
  `WebSocket` 19、`agent.env` 27、`classCode` 24、`QSettings` 11、托盘 `QSystemTrayIcon` 5、
  推流 `H264Streamer` 2、`VncClient` 1、`OtaUpdate` 1。
- 单实例：`src/system/singleinstance.{h,cpp}` 两道闸——`Global\`/`Local\` 互斥体
  `StelarithAgentQt_Singleton` + `QLockFile`（`agent.lock`）。
- 构建口径：`CMakeLists.txt` 的 `add_executable(stelarith-agent-qt …)` **源码显式枚举**，
  无 `file(GLOB … src/**/*.cpp)`；新目录不列入目标就不会被编译。

### 1.2 拆后的职责边界

| | **core（后台进程，无窗口）** | **shell（界面进程，有窗口）** |
|---|---|---|
| 应用对象 | `QCoreApplication`（无 GUI 依赖） | `QGuiApplication` / `QApplication` |
| 云端链路 | WS 连接、握手注册、心跳、断线重连、报文收发（`wire/AgentSession`） | **不直连云端**（§10.9 纯净 UI 延伸到进程边界） |
| 指令执行 | 锁屏 / 关机 / 通知 / 远控注入 / 课表强制下发 / 自动化规则 | 只把用户动作经 IPC 发给 core，不管结果 |
| 媒体与抓屏 | 抓帧（`capture/` DXGI）、H264 推流、音频 / TTS / 降噪、歌词 | 收帧渲染；不碰采集 API |
| OTA | 版本检查、下载、补丁、安装排队、失败回滚 | 只展示 core 上报的升级状态与进度 |
| 策略与身份 | 策略判定、设备身份（agent.env）、归属（classCode）、日志 | 展示身份快照；发起「换班 / 移出」动作请求 |
| 插件宿主 | 插件加载、SDK 桥接、数据枢纽（`plugin/pluginhost.*`） | 只渲染 core 推来的插件 UI 素材 |
| 界面 | 无窗口、无托盘、无 QML 引擎 | QML 界面、系统托盘、灵动岛、通知横幅、设置页、OOBE 引导 |
| 持久化 | 后台开关、身份、归属、课表、策略写 QSettings / agent.env | 仅界面态（窗口位置、岛展开态）本地缓存 |

### 1.3 不拆会怎样

- **故障互相传染**：界面卡顿 / 岛渲染异常连带抓屏掉帧；插件或 QML 崩溃带走整个被控端，
  云端掉线、指令断收。现状单进程下这两条没有进程边界可挡。
- **装配层继续膨胀**：main.cpp 虽只做装配，仍混着策略与后台状态；新增域只能继续往主程序塞，
  §0「行数只降不升」的余量被一点点吃掉。
- **无法独立演进**：界面改版必须重发整个被控端；后台链路升级不能与界面解耦；
  界面层（QML/岛）与后台域无法分别单测、分别回滚。
- **崩溃面不可分**：出事后无法区分「是后台链路挂了还是界面挂了」，日志与归因混在一个进程里。

---

## 2. 进程模型

### 2.1 进程形态

- **core**：可执行体 `stelarith-agent-core.exe`（命名为落地时定，本文先叫 core）。无窗口、
  不建托盘；可在 Session 0（计划任务 / SYSTEM）与 Session 1（手启）下存活。
- **shell**：可执行体 `stelarith-agent-shell.exe`。只在交互会话 Session 1 出现；
  依赖 core 提供后台数据，core 不在时进入「服务未运行」展示态并尝试拉起 core。
- 今日骨架不含第二个可执行目标；`CoreApp` / `ShellApp` 只是进程内装配占位类。

### 2.2 启动顺序

1. **安装器 / 计划任务入口** → 起 core。core 完成单实例占锁、身份加载、WS 握手。
2. core 就绪（IPC 通道监听就位 + 首份身份快照可发）后拉起 shell。
3. **用户手动唤起**（桌面快捷方式 / 托盘残留）→ 先探测 core：
   - core 在跑 → shell 直连 IPC；
   - core 不在 → shell 拉起 core，等待 IPC 就绪（带超时），超时后显示「服务未运行」。
4. 开机自启只挂一个入口（core），shell 由 core 拉起；计划任务不改挂第二个进程。

### 2.3 单实例归属

- **全局互斥体与文件锁归 core 持有**：现有 `Global\StelarithAgentQt_Singleton` 两道闸
  （互斥体 + `QLockFile`）由 core `acquire()`；core 退出才释放。
- shell **不抢全局锁**，只做「core 是否在跑」探测（IPC 端口 / 管道是否存在 + 握手令牌校验）。
  shell 可选加一把会话内防重复开窗锁（`Local\` 命名空间即可），不参与全局唯一性。
- 双开判定：连开两次，只能有 **1 个 core + 至多 1 个 shell**；第二个唤起者连到既有实例即可。
- 历史遗留问题：跨 Session 0（计划任务 SYSTEM）/ Session 1（交互桌面）双开，`Global\` 互斥体
  跨会话可见是设计目的；该项在 AGENTS.md §8.1 至今**未实证**，双进程落地时必须补测。

### 2.4 崩溃互相拉起

| 故障 | 对端行为 | 拉起策略 |
|---|---|---|
| **core 崩溃** | shell 检测 IPC 断开 → 展示「服务未运行」；指数退避重试连接（1s / 2s / 5s / 10s 封顶） | shell 或独立引导器（看门狗，远期项）按退避间隔拉起 core；连续 N 次失败后停止重试并留日志，不进入死循环 |
| **shell 崩溃** | core 检测 IPC 断开，**不自动反复拉起**（避免界面进程死循环）；继续保持云端在线与指令执行 | 下次用户唤起（或 core 在策略允许的场景下按需拉起）再启 shell；事件写日志 |
| **core 启动失败** | shell 进入离线展示态，不伪造在线；错误原因经 IPC 最后一帧或共享日志带出 | 不盲目重试，落待人工 / 下次开机再试 |

> 独立看门狗引导器是远期骨架（saved 备忘已记「独立引导看门狗工程骨架」），不在本次范围；
> 2.4 的拉起职责先由 shell / core 互探承担，看门狗落地前不做承诺。

### 2.5 退出协议

1. **shell 退出**：只关界面进程；core 继续后台运行，不连带退出。托盘退出菜单的「退出被控端」
   是例外指令：shell 经 IPC 发 `shutdown` 指令给 core，core 完成落盘后退出，再通知 shell 收尾。
2. **core 退出**：先发 `shutdown` 通知 shell（带原因：正常退出 / OTA 重启 / 被远端指令停），
   shell 收到后保存界面态并退出；core 等 shell 确认或超时（建议 3s）后释放锁退出。
3. **OTA 重启**：core 主导——先通知 shell 退出，下载安装完成后由引导器 / 计划任务重新拉起两者。
4. 任何进程被强杀（任务管理器 / 崩溃）：锁由 OS 随句柄关闭释放（现有 QLockFile 语义已验证），
   下次启动不残留僵尸锁。

### 2.6 Session 0 / Session 1 场景

| 场景 | core | shell | IPC 可见性要点 |
|---|---|---|---|
| 计划任务开机自启（Session 0, SYSTEM） | 常驻后台 | 无（无交互桌面） | 管道需 `Global\` 命名空间 + 受限 ACL；Session 0 不拉起 shell |
| 用户登录后（Session 1） | 已在跑或被唤起 | 由 core 拉起 | 跨会话连接管道，ACL 允许交互会话访问 |
| 手启调试（Session 1） | 可由 shell 拉起 | 前台 | 同会话管道即可，回退 Local 命名空间 |

---

## 3. 通信协议

### 3.1 选型

- **首选 QLocalSocket**（底层 Windows 命名管道）：已有 Qt 依赖，跨会话 / 跨进程可用，
  与 0.8.0 总览决策一致。备选裸 `CreateNamedPipeW`（后期性能 / ACL 受限场景再评估）。
- 管道名（落地定）：`stelarith-agent-core`；Session 0/1 互通时走 Global 命名空间，
  同会话调试可退回 Local。
- **禁止在 IPC 上跑 QML**（总览 §3 步二）：不传输 QML 源码 / 组件树，只传数据快照与指令；
  界面结构两端各自维护。

### 3.2 消息帧格式

定长小包头 + 负载，字节序小端（Windows 本机）：

| 字段 | 长度 | 说明 |
|---|---|---|
| `magic` | 4B | 固定 `0x53 0x54 0x45 0x4C`（"STEL"），防脏数据误判 |
| `protocolVersion` | 1B | IPC 协议版本，握手时协商（见 3.5） |
| `msgType` | 2B | 见 3.3 分类枚举 |
| `flags` | 1B | 位标记：是否二进制负载 / 是否请求应答 / 分片位 |
| `payloadLen` | 4B | 负载字节数（≤ 单帧上限，超限走分片） |
| `seq` | 4B | 序列号，请求-应答配对用；通知类可填 0 |
| `payload` | `payloadLen` B | JSON（状态 / 指令 / 小消息）或二进制（帧数据） |

- JSON 负载用于状态快照、指令、应答；二进制负载用于抓帧 / JPEG / 音频块，走独立优先级通道
  （或同连接内单独队列），不与控制消息互相阻塞。
- 分片：超大负载按固定块分片，`flags` 带首片 / 中间片 / 末片；接收方重组后再上抛。

### 3.3 消息分类（与总览一致，三类）

| 类 | 方向 | 例子 | 负载形态 |
|---|---|---|---|
| **状态** | core → shell | 身份快照（uid / 校名 / 校区 / 班名 / 版本）、在线状态、升级进度、岛素材数据、插件 UI 数据 | JSON |
| **指令** | shell → core | 通知确认、换班 / 移出、打开设置、手动检查更新、退出被控端、远控动作转发 | JSON + `seq` |
| **帧数据** | core → shell | 抓帧 / JPEG / 音频块（岛字幕、歌词等） | 二进制，分片 |

### 3.4 鉴权

- 本机 IPC 鉴权用**同道令牌**（与云端 WS 令牌不同源）：core 启动时在 `%LOCALAPPDATA%`
  受限 ACL 文件生成随机令牌；shell 拉起时由命令行参数 / 该文件读取，握手首包携带。
- 握手流程：连接建立 → shell 发 `hello {token, protocolVersion, shellRole}` → core 校验令牌
  （不符直接断开）→ 回 `welcome {coreVersion, protocolVersion, capabilities, 身份快照}`。
- 令牌不落仓库、不进日志；文件 ACL 只允许当前用户 / SYSTEM 读。

### 3.5 版本协商

- 握手交换 `protocolVersion`：取双方都支持的最高版本；不兼容（主版本号不一致）→ 拒绝连接，
  shell 显示「版本不匹配」并留日志，不强行解码对端帧。
- 能力位 `capabilities`：core 告知支持哪些指令 / 帧类型；shell 按能力渲染，未知能力静默忽略。
- 两端版本号仍以仓库根 `VERSION` 为唯一真源（AGENTS §13），core / shell 副本由 `version.mjs` 同步；
  本次骨架**不改版本号**。

### 3.6 背压 / 超时 / 重连

- **背压**：控制通道维护未应答请求上限；二进制帧通道按 shell 消费速度投递，core 侧队列超限
  丢弃最旧帧（抓帧场景允许丢帧，不允许队列无限膨胀）。
- **超时**：指令类请求默认 5s 超时未应答判失败；握手 3s 超时；心跳 5s 间隔、连续 3 次丢失判断连。
- **重连**：shell 侧指数退避 1s → 2s → 5s → 10s 封顶；重连成功后 core 重推全量状态快照，
  shell 不依赖断线期间的增量。
- **断线清理**：断连后双方清空对端句柄与未完成请求，避免半开连接复用。

---

## 4. 数据与状态归属

### 4.1 归属表

| 数据 | 唯一读写方 | shell 获取方式 | 现状参照 |
|---|---|---|---|
| 设备身份 `STE_QT_UID` 等（agent.env） | **core** | IPC 身份快照只读展示 | `src/domain/agent_identity.*`；agent.env 路径真源现挂 main.cpp 的 `agentEnvPath` |
| 归属字段 `classCode` / 班名 / 校区 / 学校 | **core** | 快照展示；换班 / 移出经指令请求 | `src/domain/class_identity.*`；main.cpp 内 `classCode` 引用 24 处 |
| 后台设置（策略 / 课表 / 通知偏好 / 安全模式） | **core**（QSettings） | 快照 + 变更事件 | `src/domain/settings_domain.*`、`src/core/AgentSettings.h` |
| 界面态（窗口位置、岛展开 / 收起、当前页） | **shell** 本地缓存 | 不经过 core | 现散在 QML / 岛状态，落地时归 shell |
| 插件宿主与插件数据 | **core** | 插件 UI 素材 / 状态经帧数据 / 状态消息推来 | `src/plugin/pluginhost.*`、`plugin_data_hub.*`、`StelarithPluginSDK.h` |
| 日志 | **core** 写后台日志；shell 界面态异常记本地小段 | shell 不写后台日志 | 现有 `p3log/` |
| 课表 / 作息 / 自动化规则 | **core** | 展示与编辑指令经 IPC | `src/schedule/`、`src/automation/` |

### 4.2 迁移中的状态双轨

- 影子并行阶段（§5.3）：同一套持久化文件先由单进程写入；双进程模式下 core 接管读写，
  shell 只读快照。切换前不新增第二份本地存储，避免双写漂移。
- agent.env / QSettings 文件路径不变，只换「谁打开它」；迁移期保留旧路径兜底读取。

### 4.3 回滚点

| 阶段 | 回滚动作 | 回滚后状态 |
|---|---|---|
| 接口冻结（步 1） | 骨架不接构建，删掉目录即回滚 | 单进程现状不变 |
| 域抽离（步 2） | feature flag `CORE_SHELL_SPLIT=0` 切回进程内直调 | 回到单进程装配 |
| 影子并行（步 3） | dev 包内关闭双进程模式，恢复单二进制运行 | 与步 2 一致 |
| 切换发布（步 4） | 装机包回退上一版单进程 release 包；本地旧包保留一版本 | 整机回到单进程 |

> 每个回滚点都不要求云端配合；持久化文件格式向前兼容，回滚后老版本能读新格式写入的记录
> （新字段缺失按默认值处理）。

---

## 5. 迁移路线

> 前置（来自 0.8.0 总览 §4）：**main.cpp ≤ 2,000 行 + IPC 定稿** 才允许切进程；
> 2026-12-25 复核：`main.cpp` 已是 456 行（门槛满足），IPC 编解码、QLocalSocket 通道、进程内直调、令牌存取、会话握手、握手指令超时、Shell 退避重连与重启 core 进程回调均已落地；真实双进程联调（独立辅助进程）27 项通过。剩余前置为后台域/界面域搬入与双目标装配。
> 结构性改动开工前必须拿到明确点单（AGENTS §10.8）；2026-12-25 用户已点单并入 0.8.0。

### 步 0 —— 骨架与接口冻结（本次交付）

- 交付：本设计稿 + `src/core_shell/` 空骨架（`CoreApp` / `ShellApp` / `IpcChannel` /
  `IpcMessage` / `AgentIdentitySnapshot`）。
- 状态：不进 CMake 目标、不接 main.cpp；规模门禁内；纯 TODO 注释。
- 验收：grep `CMakeLists.txt` 无 `core_shell`；`git status` 只有新增文件；不跑 cmake。

### 步 1 —— main.cpp 降到 2,000 行以内（不产生新进程）

- 继续把混在装配里的策略 / 后台状态搬入既有域目录；装配层薄到能被两个进程各自复用。
- 每搬一个域：构建 + 离屏自检绿灯 + 单独提交（AGENTS §10.2「搬家不改逻辑」）。
- 回滚：纯目录搬迁，git  revert 单提交即可。

### 步 2 —— IPC 定稿与进程内直调实现

- 按 §3 定帧格式 / 鉴权 / 版本协商；`IpcChannel` 先以进程内直调实现（无真实管道），
  `CoreApp` / `ShellApp` 在同一进程内分别装配后台域与界面域。
- feature flag 控制模式；老路径默认开。
- 验收：进程内模式行为与现状逐项一致；IPC 消息编解码有离屏单测。

### 步 3 —— 影子并行（dev 渠道真机对照）

- 双进程模式编译进 dev 包，固定测试身份 `test_n7_20091211` 在本机 / 教室机跑双进程；
  与同版本单进程基线对照指标（§5.1）。
- 覆盖：shell 崩溃 / core 崩溃 / 断线重连 / 跨会话拉起 / OTA 前后退出重启。
- 不进 release；发现劣化即在 dev 内修，不带问题进步 4。

### 步 4 —— 切换 release

- release 渠道默认双进程；单进程二进制保留一版本作回滚包；安装器 / 计划任务 / 自启 /
  卸载清理同步改造（风险见 §6）。
- 灰度顺序：先测试机 → 少量教室机 → 全量；每批观察崩溃率与在线率。

### 5.1 验收指标（实测口径，不预估数值）

| 指标 | 测量方式 | 对比基线 |
|---|---|---|
| 启动时延 | core 到 WS 握手完成、shell 到可交互两个时点分别计时 | 单进程同版本基线 |
| 常驻内存 | 稳态 10 分钟后 RSS，core / shell 分列 | 单进程基线 |
| 崩溃率 | 7 天窗口内进程崩溃 / 拉起次数（core、shell 分列） | 单进程历史窗口 |
| IPC 重连成功率 | 主动断连 N 次后恢复比例；重连耗时分布 | —— |
| 抓屏帧率 / 延迟 | 与单进程基线对比，不劣化（实测数据说话，不写目标值） | 单进程基线 |
| 故障隔离 | 杀 shell：core 在线不掉；杀 core：shell 离线态可拉起（总览验收项） | 行为断言 |

### 5.2 每步可独立发布

- 步 1、步 2 仍以单进程形态出包，可随日常 dev / release 迭代发布；
- 步 3 只在 dev；步 4 才改默认形态。任何一步卡住，后续步骤不启动，已发布版本不受影响。

---

## 6. 风险与红线

### 6.1 冲突点登记

| 冲突面 | 现状 | 双进程风险 | 落地约束 |
|---|---|---|---|
| **OTA** | core 主导下载 / 补丁 / 回滚；安装包只出一个 exe | 双 exe 文件替换排队：升级期间两进程都停都起；失败回滚后两边都能起来 | OTA 状态机归 core；shell 退出由 core 通知；安装包清单含两个可执行体；回滚包必须双文件齐套 |
| **单实例** | `Global\` 互斥体 + QLockFile，main.cpp 持有 | 两进程各持一把锁会互相踢；锁归属不清则双开防不住 | 锁归 core；shell 只探测不抢锁；落地复测跨 Session 0/1 双开（§2.3 未验证项） |
| **灵动岛** | 岛在 main.cpp / `src/island/`，引用密度最高（97） | 岛在 shell，事件在 core；shell 崩溃时 core 不能误判云端离线；岛素材数据走 IPC 状态 / 帧通道 | 岛渲染态归 shell，事件源归 core；断连只影响岛展示，不影响 core 上报 |
| **被控端托盘** | 托盘在 main.cpp（5 处引用），菜单动作直调后台 | 托盘属 shell；shell 未起时 core 无托盘；菜单动作必须经 IPC 到 core | 托盘「退出」= IPC `shutdown` 指令；core 后台静默运行不依赖托盘 |
| **生产安装目录** | 被控端落 `C:\Program Files\Stelarith\` | 双 exe 落位、写权限、计划任务身份、卸载清理面变大 | 本次不碰安装器 / 计划任务脚本；步 4 前单独点单改造安装链路（AGENTS 铁律 4：在跑服务不重启不 kill） |
| **计划任务 / 自启** | 现有开机自启挂单入口 | 双进程要改自启挂载与会话身份 | 自启只挂 core 一个入口；shell 由 core 拉起；跨会话管道 ACL 单独验证 |
| **插件宿主** | 插件在主进程内加载，崩溃可能带走被控端 | 插件归 core 后，插件崩溃仍影响 core；是否给插件再分进程是后续议题 | 本期不做插件独立进程；插件异常按「未安装」降级（对齐 TTS 插件化风险门槛） |
| **版本号 / 渠道** | 六处副本由 `version.mjs` 同步，dev / release 双渠道 | 双进程各带版本号，漂移风险加倍 | 仍以根 `VERSION` 为唯一真源；core / shell 副本同属生成物；本次不改 VERSION |

### 6.2 红线（本次与落地都适用）

1. **本次不接启动路径**：不改 `src/main.cpp`、不改任何 CMake 目标 / `add_executable` /
   `add_subdirectory`、不改安装器与打包脚本、不改 VERSION、不动既有 src/qml 与 cloud 仓。
2. **不跑构建**：本次不 cmake 配置 / 编译 / 打包 / 部署；骨架只做静态规模门禁与 grep 证明。
3. **结构性改动必须点单**：§5 步 1–4 开工前由用户明确点单（哪个域、是否同步发版）；
   自己发现的问题只登记、不动手（AGENTS §10.8）。
4. **纯净 UI 边界**：shell 进程内也不直连云端 WS、不解析原始业务 JSON、不做后台判断（§10.9 延伸）。
5. **不新建第二套组件 / 令牌体系**：界面仍只认 `Theme.qml` + QtShadcn；IPC 令牌与云端令牌分开。
6. **在跑服务不动**：云端 8788 / 站点 8090 / 在线被控端实例不重启不 kill；验证另起隔离实例。

### 6.3 未验证项（如实记账）

- 跨 Session 0（计划任务 SYSTEM）/ Session 1（交互桌面）双开与管道互通：设计上 `Global\`
  命名空间可覆盖，缺真机实证（承接 AGENTS §8.1 遗留）。
- 双进程内存 / 帧率 / 崩溃率目标值：本文不预估，步 3 影子并行实测后填。
- 独立看门狗引导器：职责与形态未定，不在本次骨架承诺。
- 插件是否需要独立进程隔离：本期不结论。

---

## 7. 本次交付物与验证口径

### 7.1 骨架清单（`Stelarith-control-qt/src/core_shell/`）

| 文件 | 角色 | 说明 |
|---|---|---|
| `IpcMessage.h` | 接口头 | 帧头 POD、消息类型枚举、协议常量；纯数据结构 |
| `AgentIdentitySnapshot.h` | 接口头 | 身份 / 归属快照 POD（core → shell 状态消息载体） |
| `IpcChannel.h` / `.cpp` | 通道抽象 + 空实现 | 连接 / 断开 / 发送 / 回调注册接口；空体 + TODO |
| `CoreApp.h` / `.cpp` | core 进程装配占位 | 后台进程入口骨架；空体 + TODO，不引用 main.cpp |
| `ShellApp.h` / `.cpp` | shell 进程装配占位 | 界面进程入口骨架；空体 + TODO，不引用 main.cpp |

### 7.2 零接入证明

- `Select-String CMakeLists.txt` 无 `core_shell` 引用；现有目标源码为显式枚举，新目录不会被 GLOB 收编。
- 骨架不 `#include` main.cpp，不被任何 `add_executable` 列入；`git status` 本次只新增上述文件。
- 规模门禁：`.h` ≤ 300 行、`.cpp` ≤ 600 行（`test-file-size.mjs`）；新文件不出现上帝类信号。

### 7.3 结论口径

- 本次改动**不影响 0.7.0 构建**：无 CMake 变更、无源码接入、无构建执行；骨架仅静态存在于源树。

---

## 8. 生产装配进度（dev 第一段，2026-12-25）

> 上文 §7 记录的是 2026-12-06 的初始骨架状态；当前实施以本节为准。

| 项 | 状态 |
|---|---|
| 主目标 `stelarith-agent-qt` 纳入 `src/core_shell/` 与会话层 | ✅ 已编译 |
| 角色分流（按 exe 名）：`stelarith-agent-core.exe` / `stelarith-agent-shell.exe` / 原 `stelarith-agent-qt.exe` | ✅ dev 第一段 |
| headless core：跳过托盘/岛/面板/OOBE 弹窗；保留 WS/课表/自动化/插件/后台域；`IslandOverlay::instance()` 返回 nullptr 且调用点判空 | ✅ |
| shell：现有 Ela `PanelShell` + 托盘/岛；经 IPC 收 StateSnapshot、发 reconnect/ota.check/ota.start/config.reload/actions.exec；托盘退出经 Shutdown 给 core | ✅ |
| shell 拉起/重拉 core、僵尸锁兜底 | ✅ 隔离实测 |
| 安装器 / 自启 / OTA 双文件 / 卸载双文件 | ⏳ 第二段 |
| 双进程切默认、单进程退场 | ⏳ 未做（当前保持单进程默认） |

实测证据（2026-12-25）：`stelarith-core-shell-ipc-test` 153/153；`stelarith-core-shell-process-test` 27/27；隔离目录真实 `core` 与 `shell` 双进程握手、Ela 面板打开（截图 `C:/Users/Administrator/AppData/Local/xjk_split_test/shell_real.png`）、杀 core 后 shell 重拉并重新握手；无窗口 core 独立运行 270s 未崩溃。
