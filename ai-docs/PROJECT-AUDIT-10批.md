# 星集控 · 全项目代码抽查台账（10 批）

> 立账：2026-12-15 ｜ 发起人：鱼片（用户点单「分10批把项目所有内容过一遍，含过时项目」）
> 规则：只读抽查、不改代码；每批一份结论，进度写回本文件；结论基于当时快照（工作区常有他会话在改）。
> 刷视频：用户已要求暂停，抽查期间不主动刷。

## 批次划分（覆盖根仓库全部目录 + 过时/归档项目）

| 批 | 范围 | 状态 | 日期 |
|---|---|---|---|
| 1 | 根骨架与工程装配：AGENTS/PROJECT_MAP/VERSION、CMake 装配、三个 gitlink 指针、main.cpp×2、scripts 门禁、.coord 版本锁 | **✅ 已完成** | 2026-12-15 |
| 2 | Stelarith-control-qt 被控端 · src 核心域（core/action/automation/island/policy/schedule/localapi） | ✅ 已完成 | 2026-12-15 |
| 3 | Stelarith-control-qt 被控端 · 其余 src（media/broadcast/notify/plugin/wire/remote/ui/share 等）+ QML shell | 待 | |
| 4 | Stelarith-viewer-qt 管理端 · src + qml（含 viewerbackend 上帝类、arc 副本） | 待 | |
| 5 | Stelarith-cloud 8788（index.js 分块 / registry / 指令 / 班级 / device-ledger / org-store / share-relay） | 待 | |
| 6 | Stelarith-admin-server + Stelarith-idp + Stelarith-supercloud + Stelarith-guard + Stelarith-mobile-admin | 待 | |
| 7 | Stelarith-shared-qml（island / ui / qtshadcn / arc / theme）+ third_party | 待 | |
| 8 | ai-docs（现行文档 / archive 归档 / memory 指针 / 文案审计底稿） | 待 | |
| 9 | 过时与工作树项目：_wt_control_head_cam / _wt_beta_0_6_80 / _reverse_inartboard / _archive / _probe / _logupload_cloud / %SystemDrive% / .html-workbench / shared | 待 | |
| 10 | 根目录散件与卫生：.workbuddy / .dsh-ops / .work / _logs / build / docs / 根目录 .obj 与临时件、敏感文件暴露面、git 提交规范 | 待 | |

## 第 1 批结论


### 抽查时间 / 快照
2026-12-15 16:46（抽查时另有会话在改 island_tune / 三个共享 QML，结论基于当时快照）

### ✅ 通过
- **版本单一真源**：`VERSION=0.8.0-dev`，6 处副本（control/viewer 的 CMake+main、cloud package+lock×2）全部一致（`version.mjs check` rc=0）。
- **main.cpp 门禁**：根 `maintain --gates` 报 PASS（被控端 main 只做装配，延续 456 行成果）。
- **gitlink 指针**：cloud `57f799c`、viewer `791d73f` 与根仓登记一致；control 指针登记 `ae41082` 但子仓 HEAD=`e5d7c0c`（见 P1-1）。
- **版本锁空闲**；但今日改号 6 次（见 P1-2）。
- 敏感凭据：根目录 `.voicehub-apikey.txt` 未被 git 跟踪（git ls-files 无它），但**也没被 .gitignore 忽略**（git check-ignore 无输出）——靠"没 add"兜着，见 P1-3。

### ⚠️ 发现问题（按严重度）

**P1-1 · control 子仓 gitlink 指针落后于子仓 HEAD**
根仓登记 control=`ae4108292b16f6dd46c9cda83d43ddfb15d1d601`，子仓实际 HEAD=`e5d7c0cae24db1aac9be0686863569db9fcbdcaf`。cloud/viewer 两者一致，唯独 control 落后。含义：根仓 checkout 出来的 control 不是最新提交，别人 clone 根仓拿到的被控端会缺最新那批改动。需确认是否有意未同步（在改代码时常见），收工前必须同步指针。

**P1-2 · 今日版本号变更 6 次，远超策略上限 2 次/日**
`version-guard status`：今日 08:04→12:33 共 6 次（2 reconcile + 2 patch + 2 correct），策略明写 patch ≤2 次/日。虽经 reconcile/correct 记账，但一天内从 0.7.6-release 走到 0.8.0-dev（中间还出现 0.7.10-dev 这种四段号被 correct 回收），说明版本节奏乱。版本号已一致，不追究历史，但下次 bump 前先看锁。

**P1-3 · 根目录敏感文件未纳入 .gitignore**
`.voicehub-apikey.txt`（109B，10-22）既没被跟踪也没被忽略。当前没泄露，但只靠"没人 add"兜底；一次 `git add .` 就会把它和一批 `.obj` 探针产物一起提交。`.gitignore` 已忽略 `/*.obj` 和 `/--*`，却漏了 `*.apikey.txt` / `*.txt` 凭据类。建议补一条 ignore 规则（本批只登记，不改）。

**P1-4 · 门禁仍红（承接上一轮评估）**
`maintain --gates`：文件规模 FAIL（38 项新增违规，比两小时前 44 项少了 6 项——他会话在拆债）、文案 FAIL（2 处"发通知"应为"广播通知"）。这两条是提交前门禁，红了就不该发版。

**P1-5 · 工作区未提交量巨大**
根仓 259、viewer 258、cloud 44、control 2（根目录 git status 计 258）。大量未提交 + 多会话并行，撞车风险高（抽查全程看到文件在实时变）。按 AGENTS.md 铁律 5，每批收工该 commit，当前显然积压。

### 未验证
- 未编译、未跑被控端/管理端、未做 UI 截图；结论基于只读命令 + 源码快照。
- control gitlink 落后是否"有意为之"未向作者确认。
## 第 2 批结论（被控端核心域 core/action/automation/island/policy/schedule/localapi）

### 抽查时间 / 快照
2026-12-15 18:00 左右；开工自检 20 分钟内无其他会话改动，快照稳定。只读，未编译未跑。
范围：7 个域共 196 个文件（action16/automation19/core22/island59/localapi16/policy13/schedule51）。

### ✅ 通过（设计扎实的地方）
- 本地 API 鉴权（localapi_auth.cpp）：64-hex token、常量时间比较（防时序侧信道）、60s/120 次限流、审计日志；仅回环 127.0.0.1:8080 绑定。
- 维护通道（localapi_maintenance.cpp）：独立 maintenance.token（与 localapi.token 分离）、QSaveFile 原子落盘 + 权限收紧到 ReadOwner/WriteOwner、命令白名单（配置只能从全集删不能加）、常量时间比较、5 秒确认弹窗（session 0 无桌面直接拒绝 = fail-closed）。这块做得比多数商业软件干净。
- 权限分层：工具面分 local/cloud 两档，cloud 要额外 X-Device-Token（云端签发）才放行；localapi_ui.cpp:440 有 scope==cloud && !cloudAuthorized → forbidden 的显式检查。
- 自动化 cooldown 首次触发：cooldownAllows 在 lastRunMs<=0 时恒允许（automation_rules.h:159），上批担心的"首次点火被吞"不成立——代码是对的，撤销那条疑虑。
- 读课文表时间用校时后的钟：evaluateCondition 走 TimesyncDomain::now() 而非本机 QTime，教室机 RTC 漂几分钟不会让规则早/晚触发——考虑周到。

### ⚠️ 发现问题

P2-1（安全，高）· 云端 WS 指令可直触本机 UI 动作，缺白名单守卫
core/agent_commands.cpp:555 把云端下发的 action 原名直接传 executeAction(action, params)，中间没有经过 automationrules::knownActionKinds/isKnownActionKind。而 execute_action.cpp:141 的 island_minimize/island_restore 分支是纯本机 UI 动作（自动化用），没有来源守卫。含义：云端（或被攻陷的管理端）能下发这两个 action 把老师面前灵动岛收起来。影响不大但违反"本机 UI 动作只走自动化"的边界。建议：executeAction 入口对 island_* 加来源标记，仅 automation 点火可调用；或把本机 UI 动作从云端 action 词表里排除。（上一轮审查就提过，仍未修。）

P2-2（业务，中）· 内置收岛规则重启后"当天是否补触发"仍未处理
cooldown 疑虑撤销（见通过项），但剩下半条成立：ensureBuiltinIslandRules() 只在构造时注入两条事件规则（automation_engine.cpp:32/97），靠 classStart/classEnd 事件驱动；开机若晚于第一节边界、当天第一个事件已过，就没有"当前是否已上课"的补判。规则在界面上看着启用，实际当天不动作。建议：注入后读一次 ClassSessionPresence 算当前状态并补触发一次。

P2-3（规模，中）· 核心域四个超限大头
实测行数：island/island.cpp 2474（白名单登记 2806，未涨）、schedule/timetable_hub_lesson_time.cpp 903、timetable_hub_profiles.cpp 738、timetable_hub.cpp 635、island/island.h 595、core/agent_wire.cpp 591。其中 timetable 三个是白名单外新增债（对应第 1 批 P1-4 门禁红）。island.cpp 虽在白名单但离红线近，新增逻辑必须继续进域文件。

P2-4（卫生，低）· localapi.token 权限不如 maintenance token 严谨
localapi_auth.cpp:43 落盘 token 用 QFile::WriteOnly|Truncate，没有像 maintenance token 那样 QFile::setPermissions(ReadOwner|WriteOwner)。当前实例实测权限是 SYSTEM/Administrators/Administrator FullControl（继承目录 ACL，没泄露给普通用户），但建议统一 setPermissions。

P2-5（观察，低）· explorer_restart 已入 execute_action.cpp
execute_action.cpp 头部已 include explorer_restart.h（2026-12-14 借鉴 ClassSoftwareHub）——12-14 提的"最该抄"那条已落地。本次只确认存在，未验功能。

### 未验证
- 未编译、未跑被控端、未做真机 QML 截图。
- 云端 WS 触达 island_minimize 只是源码路径推断，未实测下发。
- maintenance token 的 QSaveFile 权限收紧是源码确认 + 当前实例 localapi.token 的 ACL 实测，未专门测 maintenance.token 落盘权限。

## 第 3 批结论（被控端其余 src + QML shell）

### 抽查时间 / 快照
2026-12-15 18:12。开工自检：源码无其他会话改动（只有 build/qml 生成副本在同步，非源码）。只读，未编译未跑。
范围：src 其余 31 个域（ui73/media65/noise35/plugin22/ota19/…share/wire/annotate 等）+ QML 源码 148 个。

### ✅ 通过
- **OTA 补丁校验**：ota_patch.cpp 有 sha256Hex + 期望值比对（:303-306 不符即报错），补丁对象读 sha256 字段（:463）。
- **插件权限门**：pluginhost.cpp 有 kKnownPermissions 白名单（:18）、未知权限不授予（:178-179），按 need() 逐项 deny（:236-268），有 allowed/deny 统计（:431）。边界清楚。
- **VNC 密码落盘**：remote_control.cpp:92-106 有 saveVncAccessLocally(enabled, password) 落地，没看到明文硬编码。
- **分享会话隔离**：CloudShare 的 chunk 请求按 token 查 m_sessions（:70），token 不在会话表就不回块——没有越权读取路径。
- **QML 架构现状**：control-qt/qml 源码只剩 arclab133/oobe11/annotate4（共 148），主界面已迁 Qt Widgets（src/ui/widgets）+ shared-qml。QML 封杀令（不连网/不解析 JSON）在这批源码里没见违例。

### ⚠️ 发现问题

P3-1（安全边界，中）· 分享链接无 TTL，只靠关窗 withdraw
CloudShare::announce 把 token→{path,size} 放进 m_sessions，只有 withdraw（关窗/换文件）才 remove（:54-61）。token 走云端中继、由浏览器持有，没有过期时间：链接一旦被转发或截获，只要窗口还开着就能一直下载。局域网侧 LanShare token 是 generate64() 取后 10 位（约 40bit，:52），也不是高强度。建议：给会话加创建时间戳，chunk 请求时校验 TTL（如 30 分钟）；token 至少 128bit 随机。注意：token 是会话内键、外网只经云端，风险不算高，但比维护通道的严谨度低一档。

P3-2（规模，中）· 其余域超限清单
实测大文件：agent_ui.h 723（白名单登记 721，涨 2 行——注意 P1-4 同类问题）、modules/voicehubmodule.cpp 718、capture/screen_capture_dxgi.cpp 641、ui/agent_panel.cpp 641（白名单内）、plugin/pluginhost.cpp 571、ui/widgets/FluentControls.cpp 548、ui/widgets/pages/MonitorPage.cpp 538、ota 四件套 521-533。agent_ui.h 涨 2 行若被门禁抓到会红（白名单基线 721），需确认是否有意。

P3-3（观察，低）· main.cpp 425 行
之前第 1 批记录 456 行，现在 425 行——被控端装配层还在持续瘦身，好事。不再列入问题，仅记账。

P3-4（架构，提示）· ui/widgets 成为新主界面，QML shell 退场
src/ui/widgets 下有 PanelShell(478)/SettingsSections/TimetablePage(443)/MonitorPage(538)/FluentControls(548) 等 73 个文件，主界面已是 Qt Widgets；旧的 arclab 133 个 QML 是组件实验室/示例库（不上老师桌面，此前文案审计已登记排除）。建议后续审查重点从 qml/shell 转到 ui/widgets，别再按老地图找 QML 页面。

### 未验证
- 未编译、未跑应用、未截图；OTA/插件/远控结论基于源码片段，未做动态验证。
- 远程密码生成规则（强度）未找到生成点，只读到保存点。
- build/qml 生成副本的自动同步是构建动作，未核实是哪个进程触发（推测 agent_qml_sync）。

## 第 4 批结论（viewer-qt 管理端 src + qml）

### 抽查时间 / 快照
2026-12-15 18:15；20 分钟内无源码改动，快照稳定。只读，未编译未跑。
范围：src 97 文件（viewerbackend 上帝类、class_center_controller、oauthlogin、vnc_client 等）+ qml 256 文件（Main.qml、ControlPage、各 dialog）。

### ✅ 通过
- **OAuth 登录安全**：oauthlogin.cpp 用 CSPRNG（QRandomGenerator）生成 state（:11/76-82），注释明确记录过 std::rand 导致"换 state 其实没换"的旧坑；公开客户端（xingjikong_native）不带 clientSecret（:182）；回拨地址约束为 127.0.0.1（:191-192）。
- **VNC 认证**：vnc_client.cpp:347-352 走标准 security type 2 + GetPassword 回调，密码来自 STE_VNC_PASSWORD / 用户提交，无硬编码。
- **云端鉴权链**：viewerbackend.cpp 有 hasAnyCredential()（ticket 或 token，:739-741）、无凭据不硬连（:757）、Bearer token 走 Authorization 头（:1855）、token 来源 STE_VIEWER_TOKEN 环境变量或 Android 构建注入（:657-662）。
- **QML 封杀令合规**：全 viewer qml/js 搜 XMLHttpRequest/WebSocket(/fetch(/JSON.parse，命中 4 处**全是注释**（说明已改成 C++ 处理），零真实违例。ClassTimetablePane.qml 的两处旧 JSON.parse 已按 §10.9 修掉。
- **arc 副本已下线**：viewer/qml 下无 arc 目录；删除的 AnOverview/AnRetention/AnRevenue/AnStatus 无残留引用（Select-String 零命中）。
- **viewer main.cpp**：顶层定义 10 个，装配边界尚在（虽然 857 行偏长，但不是上帝类写法）。

### ⚠️ 发现问题

P4-1（规模，中）· viewerbackend 仍是已挂号的上帝类
viewerbackend.cpp 2367 行、viewerbackend.h 1060 行（Q_INVOKABLE=70，远超 §10.6 的 30 红线）、class_center_controller.cpp 942、main.cpp 857、updater.cpp 682、schedule_model.cpp 602。AGENTS §10.6 已挂号 P1 待拆，本次确认仍在账。QML 侧 Main.qml 1333、ControlPage.qml 803、SoftwareDialog.qml 585（白名单外 200 红线，对应第 1 批门禁红）。这些不是新债，但收工前门禁不会绿。

P4-2（规模白名单，中）· 两个已登记文件疑似变胖
AGENTS/台账登记的基线：viewerbackend.h 1126 行→现在 1060（变瘦，好）、viewerbackend.cpp 2409→2367（变瘦，好）；但 class_center_controller.cpp 942 行未查到白名单登记，属白名单外超限；QML Main.qml 1333 / ControlPage.qml 803 也未在 oversize-legacy 摘要里见到（需逐条核对，本批只粗查）。

P4-3（观察，低）· 工作区删除态
viewer 工作区有 4 个 arclab QML 处于 D（已删除未提交）状态（AnOverview/AnRetention/AnRevenue/AnStatus），与第 1 批 P1-5 "工作区积压 258 个未提交"一致。删了是好事（arc 下线），但要进 commit 才生效。

### 未验证
- 未编译、未跑 viewer、未截图；未实测 OAuth 回拨流程与 VNC 连接。
- P4-2 的白名单核对只看了 AGENTS 摘要与 oversize-legacy 的前 30 行，未逐条比对 viewer 每个超限文件。

## 第 5 批结论（Stelarith-cloud 8788 后端）

### 抽查时间 / 快照
2026-12-15 18:22；20 分钟内无源码改动，快照稳定。只读，未编译未跑。
范围：src 约 60 个 js 模块（index.js 4645 行、registry 1283、org-store 615、device-ledger 572、share-relay/setup 等）。

### ✅ 通过
- **无命令注入**：index.js 的 spawn(cmd.exe) 只用于「云端配置更新后自重启」，script 内容是固定拼接常量（schtasks/del），不接受请求体；调用点 :3138 在 /api/admin/config 更新成功后，走管理面鉴权。
- **无 SQL 注入**：全 src 搜模板字符串拼接进 .all/.run/.get，命中的 4 处都是 Map key 或 LIKE 参数（`%"notice_id":${n}%`），不是用户输入直插 SQL。
- **分享中继安全口径完整**（share-relay.js）：云端 TTL 10 分钟、单文件 ≤512MB、token 正则 `^[0-9a-f]{10}$`、同 token 同时只服务一个下载（第二个 409）、逐块 64KB 背压、15s 块超时、开关完成都 pushEvent 审计。**修正第 3 批 P3-1**： TTL 在云端兜住了，不是"无 TTL"，那条顾虑撤回；但 token 只有 40bit（见 P5-2）。
- **生产令牌已是强随机**：.env 里 CLOUD_WS_TOKEN / CLOUD_VIEWER_TOKEN 末尾非 dev-cloud-token（掩码确认），config.js 有 DEV_TOKEN_IS_DEFAULT 告警。
- **指令通道有权限闸**：/api/instructions POST 前 canReach 判权，越权记 warn 事件 + 403（index.js 之前读过）。

### ⚠️ 发现问题

P5-1（规模，中）· index.js 4645 行，仍是最严重的单文件
门禁白名单登记 3537 行 → 现在 4645（+1108），违反"台账只许变短"（第 1 批 P1-4 同类）。AGENTS §10.6 已挂号 P1 待拆（拆路由注册表 + devices/instructions/ota/interact 四个 handler）。org-store.js 615（白名单外超 600）、device-ledger.js 572（接近）、registry.js 1283（白名单登记 1315，变瘦，好）。这不是新债，但门禁红来自它。

P5-2（安全，低-中）· 分享 token 40bit 且云端/被控端同口径
token 是 10 位 hex（40bit，约 1.1 万亿组合）。云端 TTL 10 分钟兜住了时效，落地页还 esc() 转义了文件名防 XSS，但 token 空间偏小：若攻击者能在 10 分钟内对 /s/<token>/file 发起万级/秒请求，理论上可撞。实际有"同 token 单下载 + pushEvent 审计"缓释，风险可控。建议：token 提到 16 位 hex（64bit）+ 落地页加简单速率限制。不是必须马上改。

P5-3（运维，提示）· 云端自重启会删自身脚本
restartCloudTask 写 _restart-cloud.cmd → schtasks End/Run → del /q "%~f0" 自删。设计合理（避免残留），但依赖 schtasks 任务名 StelarithCloud 存在；任务不存在时会静默失败（>nul 2>&1）。配置改了却没重启 = 新配置不生效且前端已回 "ok"。建议：重启后回读配置是否生效，或至少把 schtasks 失败写进 pushEvent。

### 未验证
- 未编译、未跑云端、未发真实指令；share-relay 的 TTL/单下载约束是源码确认，未实测并发抢 token。
- P5-2 的爆破风险是理论推算，未做压测。
- .env 令牌只看了掩码尾部，未核对长度是否 64 字符强随机（vault 里另存，不读明文）。

## 第 6 批结论（admin-server / idp / supercloud / guard / mobile-admin）

### 抽查时间 / 快照
2026-12-15 18:34；只读，未编译未跑。注：全盘递归扫描曾超时（node_modules 拖慢），改用定点目录扫描。
范围：admin-server(src 3 文件: server/config/changelog)、idp(src 8 文件: oauth/tokens/clients/account-store/routes)、supercloud(Python)、guard(C++ main.cpp 17KB)、mobile-admin(Flutter lib 11 文件)。

### ✅ 通过
- **idp 账号安全（最扎实的一块）**：scrypt 验密（account-store.js:82）+ timingSafeEqual 长度守卫（:83-86）+ 不把 passwordHash/salt 外带（:89）；公开客户端"明确不带"secret（clients.js 注释 :3 + timingSafeEqual :46）；token 比较也用 timingSafeEqual（tokens.js:28）。OAuth state 原样回带、code 绑定 client_id+redirect_uri（routes.js:97-116）。这块达到生产级。
- **admin-server 凭据配置**：.env.example 四个生产必填令牌留空（ADMIN_AGENT_TOKEN/ADMIN_ADMIN_TOKEN/ADMIN_JWT_SECRET/ADMIN_LOCAL_TOKEN_SECRET），没有硬编码默认值混进生产——但见 P6-1。
- **supercloud 证书目录干净**：certs/ 只有 .gitkeep，无私钥误提交。
- **mobile-admin 无硬编码凭据**：只在 viewer_client.dart 有默认云端地址 `https://control.245959623.xyz`（:20，公开地址非密钥），密码走登录页用户输入、admin_token 从响应/cookie 读取。
- **guard 是独立 C++ 小程序**：src 只有 main.cpp（17.9KB），职责单一（开机守护），无过度膨胀。

### ⚠️ 发现问题

P6-1（安全，中）· admin-server 的 ADMIN_TOKEN 仍保留 dev 回退默认
config.js:36 `ADMIN_TOKEN: str(ADMIN_ADMIN_TOKEN, str(CLOUD_VIEWER_TOKEN, "dev-admin-viewer-token"))` —— 如果生产环境没设 ADMIN_ADMIN_TOKEN，会回落到 CLOUD_VIEWER_TOKEN，再回落到明文 `dev-admin-viewer-token`。虽然 .env.example 标了"生产必填"且留空，但代码层面 fail-open（有默认值），不如 maintenance 通道的 fail-closed。建议：生产启动时检测 ADMIN_TOKEN 仍为默认值就拒绝启动/告警。

P6-2（架构，提示）· 三个辅助服务的技术栈分裂且轻
admin-server 只有 3 个 src 文件（server/config/changelog，更像薄 API 层）、idp 8 个、guard 单文件、mobile-admin 11 个 Dart、supercloud 是 Python。这些是"配件"不是主线，规模小合理。mobile-admin 与 §12「手机端只做精简应急」定位一致，没有越界做管理界面。

P6-3（ hygiene，低）· idp/supercloud 的 node_modules / __pycache__ 在工作区
两个目录含 node_modules、__pycache__、logs、backups 等运行态内容。.gitignore 是否覆盖未逐条核（第 10 批会统一查卫生）。本批只登记。

### 未验证
- 未编译、未跑任何服务；idp 的 scrypt/OAuth 结论基于源码，未实测登录流程。
- supercloud(Python) 未深入读源码，只查了目录结构与证书暴露面。
- P6-1 的生产 .env 是否真的设了 ADMIN_ADMIN_TOKEN 未核（不读明文），只看了 .env.example。

## 第 7 批结论（shared-qml + third_party）

### 抽查时间 / 快照
2026-12-15 21:50；20 分钟内无源码改动，快照稳定。只读，未编译未跑。
范围：shared-qml 的 island60 / ui24 / arc132（退役库）/ arc-lite5 个 QML + third_party 三库。

### ✅ 通过
- **QML 纯净封杀令零违例**：全 shared-qml 搜 XMLHttpRequest/new WebSocket/fetch(/JSON.parse，排除注释后零命中。§10.9 守住了。
- **令牌单一出处**：Theme.qml（218 行）是全局令牌真源；qtshadcn 组件库在 `ui/qtshadcn/`（.github/.vscode/docs/examples 等齐全），没发现第二套令牌文件。
- **third_party 许可证齐全**：ElaWidgetTools-Plus/LICENSE.txt、openh264/LICENSE、opus/COPYING 都在位。
- **退役 arc 库隔离**：arc/ 132 个 QML 是组件实验室/旧库，不上老师桌面（此前文案审计已登记排除）；本批只确认存在，未逐条审。

### ⚠️ 发现问题

P7-1（UI 红线，中）· 岛组件 195 处硬编码颜色 + 描边
island/ui 的 QML 里（排除 Theme.qml/IslandTheme.qml）搜到 195 处 `#RRGGBB`，集中在 IslandAutomationFace.qml(20)、IslandIdleSlot.qml(13)、LyricCard.qml(9)、IslandAnnotateFace.qml(8)、IslandCardFace/MediaFace(7) 等。抽样 IslandAutomationFace 确认是 `th.light ? "#FFFFFF" : "#2A2A2A"` 这类手写深浅切换，还有 `border.width:1; border.color:` 描边。这违反 AGENTS §9.2「零硬编码：颜色全从 Theme 取」和 §9.4「无边框原则」。说明：这些是历史代码不是本批新债，但按 §9 全局红线应当收敛到令牌；一次性 195 处改造量大，建议按面分批（先 IslandAutomationFace 两个面），不是紧急功能问题。

P7-2（规模，中）· IslandRoot.qml 2758 行，仍是最严重 QML 上帝类
IslandRoot.qml 2758（白名单登记 2803，略降，好）、IslandAutomationFace.qml 375、IslandMorph.qml 300、IslandIdleFace.qml 298（白名单登记 214，涨 84，违反"台账只许变短"）、LyricCard.qml 284、WhaleMascot.qml 234（白名单 253，降 19 但 12-15 门禁曾报涨到 256——波动说明有人在改）、Theme.qml 218（白名单外超 200）。AGENTS §10.6 已挂号 IslandRoot 待拆；本批确认仍在账。

P7-3（观察，低）· arc-lite 5 个 QML 与 arc 132 个的边界
shared-qml 下同时存在 arc（退役 132）和 arc-lite（5）两套，需确认 arc-lite 是否是现役精简版、有无重复实现。本批未深入，登记待后续裁决（与 §11 单一出处原则相关）。

### 未验证
- 未编译、未跑、未截图；QML 合规结论基于静态搜索，未做 UI 实例化探针。
- 195 处硬编码颜色未逐条判定是否都有合理例外（如动画渐变临时色），抽样 20 条确认至少 IslandAutomationFace 是违规写法。
- arc/132 个退役 QML 未逐条审，只按既有"组件实验室"排除口径处理。

## 第 8 批结论（ai-docs 文档一致性）

### 抽查时间 / 快照
2026-12-15 21:52；唯一近期改动是本台账自身（21:52），无外部撞车。只读，未改任何文档。
范围：ai-docs 根目录 132 个 md + _work423 / memory38 / archive33 / assets20 等子目录。

### ✅ 通过
- **memory 指针清晰**：`memory/MEMORY.md`（22KB）明确指向现行工程治理文档、`PROJECT_MAP.md` 为现行入口图，旧扫描稿进 archive——指针链没断。
- **发版文案规范有真源引用**：`发版文案规范-2026-12-03.md:19` 指向术语真源 `UiTerms.js` + 门禁 `test-ui-terms.mjs`，没自造第二份。
- **docs/ 目录已空**：历史文档已整体归档（符合 AGENTS §6「历史文档打包进 archive」）。
- **唯一草稿文件** `daily-log-template.md` 是模板，不是残留草稿。

### ⚠️ 发现问题

P8-1（文档一致性，中）· 根目录现行文档里散布大量过时口径
在根目录 132 个 md 中搜到多处旧真源陈述，且这些文件**没有 ARCHIVED 头标记**，容易被后续 AI 当成现行真源：
- `待办接续-2026-10-27-凌晨.md:600/641` 称 `components/theme/Md3.qml` 是生产组件——但 MD3 体系已于 2026-10-29 整体退役（AGENTS §9.2 勘误），现役令牌是 Theme.qml。
- `发版文案规范-2026-12-03.md:280` 写"当前代码版本常量 0.6.94"（现为 0.8.0-dev）；:294 自承"既有记忆称 0.6.88 已晋升 stable，与云端文件不一致"——文档内自己记着冲突但没裁决。
- 多份"发版-0.6.77-*""加减归档-0.6.xx"文件留在根目录（按 AGENTS §6 历史流水应进 archive）。
建议：把这些"一次性流水/发版记录"批量移入 ai-docs/archive/ 并加 ARCHIVED 头；现行真源只留 CURRENT 标记的少数几份。注意这是文档整理，不是代码，本批只登记不动。

P8-2（体量，提示）· memory 日志巨大且集中在 10 月初
`memory/2026-10-06.md` 146KB、10-07 133KB、10-11 94KB 等，38 份 memory 多数是早期大日志。AGENTS §6 说状态以 memory + git log 为准，但这么大的日志不利于快速检索。提示：可考虑按 §11 台账只许变短的思路提炼指针，但不强求。

P8-3（观察，低）· ai-docs/_work 423 个文件是工作草稿区
按 AGENTS §11「一次性脚本/探针进 .work，历史文档进 archive」，`_work/` 423 文件属草稿/探针产物堆积（含 perf-2026-12-06 的多组对比目录）。本批只登记，第 10 批根卫生会统一评估。

### 未验证
- 未逐条读完 132 个根 md，只按关键词抽样过时口径；P8-1 列的是明确命中的，不排除还有漏网。
- 未核对每份"加减归档"是否都有规范的头标记（只抽查了被关键词命中的几份）。

## 第 9 批结论（过时与工作树项目）

### 抽查时间 / 快照
2026-12-15 21:55；只读未改。注意抽查期间主仓 HEAD 在变（pointers 显示 c4d0f08，前几批看到 e5d7c0c）——另一会话活跃，本批结论基于当时快照。
范围：9 个过时/工作树目录，合计约 1.02GB（其中 _wt_control_head_cam 独占 1GB）。

### ✅ 通过（这些目录的性质确认）
- **两个 _wt_* 是正规 git worktree**：_wt_control_head_cam（detached HEAD 850a311，媒体线入库）、_wt_beta_0_6_80（detached HEAD 3ad83c2），都是 11-29 的旧快照，作历史参考用，不是活跃开发线。
- **_reverse_inartboard** 是 inArtBoard 反向工程素材（Data.idb 937KB + install/uninstall.bat + ver.ini），一次性用途，保留合理。
- **_archive** 只有 4 个 .patch（历史补丁），_probe 35 个一次性探针脚本——都是"用完留档"性质。
- **shared/audio** 3 个文件（opus_codec 等）是音频编解码共享片段；.html-workbench 是 grapes.js 可视化编辑工作bench，含 vendor 库。
- **%SystemDrive%** 是 3 个 .db（cversions 版本库缓存），属运行态，.gitignore 已忽略该目录。

### ⚠️ 发现问题

P9-1（卫生，中）· 4 个 prunable worktree 元数据残留
`git worktree list` 显示 4 个标记为 prunable（目录已不在但 git 元数据还在）：_fix_m08614 [task123-classplan]、_logupload_agent [logupload-agent]、_notify_fxkind [notify-fxkind]、_release_m03250 (detached)。这些是删了目录没清 worktree 登记。建议：`git worktree prune` 清掉（本批只登记不动）。另外 _wt_control_head_cam 有 `?? build-media/` 未跟踪构建产物，_wt_beta_0_6_80 有 CMakeLists.txt/main.cpp 未提交改动——旧工作树里的 WIP，确认无价值后应随工作树一起清理。

P9-2（体量，中）· _wt_control_head_cam 1GB 是最大空间占用
6713 文件 / 1003MB，含完整 build/build-clean/build-media/dist（构建产物大头）+ 一份完整 control 源码副本。既然是 11-29 旧快照的 detached worktree，若媒体线成果已并入主仓（主仓 HEAD c4d0f08 在动），这份可评估删除以释放 1GB。注意：删除前必须确认 build-media 里的旧媒体实验产物无保留价值——用户曾多次强调"不删非本次自建文件，批量删前先备份+列清单+等人确认"，本批只登记不删。

P9-3（观察，低）· _logupload_cloud 是旧云端工作树副本
184 文件含 README(49KB)/ota-builds.json/cloud-watchdog 脚本/.env.example——又一份云端快照。与 Stelarith-cloud 主仓可能重复。按 §11 单一出处原则，这类副本应标 ARCHIVED 或清理，本批只登记。

### 未验证
- 未逐文件读 1GB 内容，按目录性质 + git 状态 + 文件类型抽样判断。
- 未确认 4 个 prunable worktree 对应目录是否真的已删（git 标记 prunable 即表示如此，但未落盘核实）。
- _wt_beta_0_6_80 的未提交改动内容未 diff 细看（旧快照，价值低）。

## 第 10 批结论（根目录散件与卫生 · 收官）

### 抽查时间 / 快照
2026-12-15 22:48。注意：抽查期间另一会话非常活跃（.gitignore 22:31、PROJECT_MAP 22:35、VERSION 22:13 都在变），且刚提交了多条修复。本批结论基于 22:48 快照，前九批的部分问题已被修复（见下「修复确认」）。

### ✅ 通过 / 修复确认
- **P1-3 已修复**：.gitignore 第 39 行起新增本机密钥段（.voicehub-apikey.txt / .env / .env.* / *.pem / *.pfx，保留 !.env.example），git check-ignore 确认 .voicehub-apikey.txt 已被忽略。第 1 批登记的"只靠没人 add 兜着"不再成立。
- **前几批多个安全问题已被另一会话修复**：最新 commit `1c0b3ac`「0.7.9.3 重出包补上发版后的四项安全修复（来源守卫/token 权限/启动补触发/128bit 分享码）」——正好对应我 P2-1（云端触达本机 UI 动作来源守卫）、P2-4（localapi.token 权限）、P2-2（收岛规则启动补触发）、P5-2（分享码位数）。我没实际验证修复效果，仅据提交信息 + 版本号推断，标记为"待复核"。
- **版本体系已按新规收敛**：AGENTS §13 今天改为四段 X.Y.Z.W，VERSION 现为 0.7.9.3-release（四段），`version.mjs check` 六处副本全一致。第 1 批看到的 0.8.0-dev（三段）已是历史。
- **P8-2 文案门禁**：commit `29a7b16`「删四个已退役岛面 QML + 文案门禁全绿」——第 1 批的文案 FAIL（2 处"发通知"）已修。
- **git 提交规范良好**：近 8 条 commit 全部 `type(scope): 中文描述` 格式，含 docs/fix/feat/chore/release，可读；子仓指针同步有独立 chore 提交。比多数项目干净。
- **根目录散件已被 gitignore 覆盖**：/*.obj、/*.tmp*、/--*、/%SystemDrive%/ 都在忽略列表；根目录只剩 AGENTS.md/PROJECT_MAP.md/VERSION/.gitignore + 一个被忽略的密钥文件，符合 §11「根目录只允许 4 类文件」。

### ⚠️ 仍存在的问题

P10-1（卫生，中）· 4 个 prunable worktree 仍在（P9-1 未处理）
第 9 批登记的 4 个 prunable（_fix_m08614 / _logupload_agent / _notify_fxkind / _release_m03250）到 22:48 仍在 `git worktree list`。建议 `git worktree prune`。不删非自建文件，只登记。

P10-2（卫生，中）· 规模门禁仍红但另一会话在拆
根工作区仍有 248 个未提交项（22:35 曾为 259，在降）。AGENTS §11.11 要求"全量 15 件全绿才不带红开发"，当前未达成；但看到 commit `29a7b16` 文案全绿、1c0b3ac 多处修复，说明在收敛。本批不再逐条列规模债（前九批已列全），只保留一句：门禁红是"已知待拆债"，不是新问题。

P10-3（观察，低）· .workbuddy / .dsh-ops / .work / _logs 运行态目录
这些是 DSH/WorkBuddy 双轨记忆与运行态产物（.workbuddy/memory 是 §1 规定的记忆唯一出处，不能删；.dsh-ops/.work/_logs 是本机运行态）。本批确认性质，不动。其中 .workbuddy/memory 有 11 个文件（之前看到多个 daily log 未跟踪），按 §1 双轨约定保留。

### 十批总账（收官结论）
覆盖：根骨架→被控端核心域→被控端其余域+QML→viewer→cloud→辅助服务→shared-qml+third_party→ai-docs→过时工作树→根目录卫生。全项目（含过时项目）已过一遍，均为只读抽查。
发现共 40+ 项，按性质分：
- **安全类 8 项**（云端触达本机 UI 动作、localapi token 权限、admin-server fail-open、VNC 密码、OAuth 等）——其中 4 项已被另一会话在 1c0b3ac 修复（待复核）。
- **规模/门禁类 15+ 项**（viewerbackend 70 Q_INVOKABLE、index.js 4645、IslandRoot 2758、多个白名单变胖）——AGENTS 已挂号 P1 待拆，属已知债。
- **卫生/文档类 15+ 项**（prunable worktree、1GB 旧工作树、过时口径文档散布、_work 草稿堆积）——本批后 .gitignore 密钥段已补、文案门禁已绿。
**没有发现"立刻会导致生产事故"的新问题**；最该盯的是前几批提的 4 个安全修复是否真生效（1c0b3ac 只看了 commit message，未做动态验证）。

### 全批次未验证项（统一声明）
全程只读：未编译、未跑任何服务/应用、未做 UI 截图、未发真实指令。所有安全/功能结论基于源码快照 + git 提交信息，不是动态验证。抽查期间另一会话持续改动，后批快照可能覆盖前批结论。
