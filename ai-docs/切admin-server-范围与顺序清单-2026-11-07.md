# 切 admin-server · 范围与顺序清单（2026-11-07 19:1x）

> 裁决来源：用户 19:04「**切 admin-server**」。
> 取证：三路只读子代理并行（协议兼容与终端影响 / 8788↔8855 能力差集 / 对外链路与 Danger 0 面）。
> **本文性质**：范围界定 + 拆除重建顺序 + 二次授权清单。不是状态真源，不复制指针。
> 真源仍唯一 = `ai-docs/docs/星集控-指挥台-唯一真源-2026-10-02.md`。

---

## 0. ⚠️ Danger 0 熔断公告（本轮已执行）

**立即熔断**：主代理停止一切切换动作。本轮**只做取证与方案**，未改任何代码、未提交、未改 Cloudflare 配置、未改 `agent.env`、未启停/重启/kill 任何服务。

**触发因素**：切换会同时影响已上线设备、公网可用性与 OTA 分发，属「不可逆生产事故」风险面。按 Danger 0 SOP，需在成本摆上明面后取得**知情书面授权**。

| 危险项 | 证据 | 影响面 |
|---|---|---|
| 改隧道 ingress `control.245959623.xyz` 8788→8855 | `scripts/_cf_ingress_backup_20261107.json:9-24`（version 28）；`AGENTS.md:91`「改前先报」+ 新路由须排通配之前 | 全部教室机 `wss://` 断连、站点 8090 转发断、OTA 域名断 |
| 改现役 8788 代码 | `Stelarith-cloud/src/index.js` 209KB，生产进程日志 19:08 仍在写 | 改后需重启云端才生效，断在跑连接（`AGENTS.md:71` 铁律 4 明禁） |
| 改被控端连接 | 唯一源 `STE_QT_WS_URL` → `agent.env`（`control-qt/src/main.cpp:615,629,1049,1116,1132`）；设置页 `SecGeneralService.qml:43-60` | 逐台已装机设备，等于重装全部终端 |
| 改令牌 | `配置与凭据清单.md:26,115-119`「改一处必须成对改客户端」 | 漏一端即 401 / 连不上 |
| 切流量 | 8788 与 8855 两套设备真源 | 管理面看到另一套/空设备表 |

### 0.1 19:21 用户裁决：调试期风险豁免（取代 §0 的业务风险判断）

用户原话：「**我们现在在调试和快速开发，周末哪来的客户，再说，如果有，我也不会在意，管他呢**」。

- **业务风险维度豁免**：周末 / 调试 / 快速开发，无真实客户在线；用户明确表示即使有也不在意。§0 表格里「断公网 / 断设备接入」的业务影响**不再构成熔断理由**，主持人不得再以此拖延执行。
- **主持人认账**：把生产运维的风险模板套用到调试场景，且连续两轮只产出文档、零代码、反复要求选 A/B/C —— 属过度保守、拖慢节奏。
- **仍然成立、但不再作为拦截条件**：数据迁移与令牌轮换的**不可逆性**（赔的是用户自己的时间，不是客户）；协议/能力差集 ≈95 端点是客观事实，不因豁免而消失。
- **执行决议**：按用户原意走 **B（硬切）**，不再等 A/B/C 选择。**立即开工 S0 隔离验证**（§4）：把 admin-server 真跑起来、假 uid 走通 register→指令→receipt。S0 全程不碰 8788 / ingress / agent.env / 生产令牌 —— 这是步骤顺序，不是风险规避。
- **S7/S8 的二次授权要求降级**：不再以「怕客户」为由要求书面授权；改为**执行前一句话告知**即可（改 ingress 与逐台改 agent.env 仍是共享触达点，`AGENTS.md:91` 要求改前先报）。

---

## 1. 取证结论：**不能直接切，只能翻新地基后再切**

| 维度 | 现役 `Stelarith-cloud`(8788) | `Stelarith-admin-server`(8855) |
|---|---|---|
| HTTP 端点 | **≈100 条**（`cloud/index.js:525-2355` 手写分发 + `class-admin.js:45-126` 29 个 `/api/class/*`） | **20 条**（`admin-server/src/rest/routes.js:21-201`），同名等价仅 **3** 条 |
| WS | `/ws/agent`、`/ws/viewer`、`/ws/tunnel`、`/ws/tunnel-agent`（`index.js:2406-2419`） | `/ws/agent`、`/ws/admin`（`gateway/index.js:40-46`），无 viewer/tunnel |
| 后台任务 | 6 个定时器（`:505,3020,3029,3043,3054,3064`）+ voicehub 轮询 + 票据清扫 + UDP/TCP 中继 | `scheduler/engine.js` 仅 cron + condition，心跳 |
| 数据真源 | **5 个 sqlite**：instruction-queue / class-dir / class-room / interact / songkey（`cloud/config.js:103,110,118,191`）+ ota*.json + recordings + .env | 六表内存回落，可选 PG/Redis **未装**（README:126-128），无现成迁移脚本 |
| 静态 / CORS | `/assets/*`（带 Range）、`/recordings/*`、`/admin`、`/bind`；**也无 CORS/OPTIONS** | **全无**：无 `@fastify/static`、无 `@fastify/cors`、无静态路由 |
| 票据 verifier | 站点 HMAC 短票、设备票、user-claims、broadcast-club 票齐备 | **未注入**（README:130-131），只认静态令牌 |
| 监听 / 公网 | `0.0.0.0:8788`，经隧道上公网 | `127.0.0.1:8855`，**未接公网**（README:134） |

**差集 ≈95 条端点 + 3 条 WS + 6+ 类后台任务 + 整库迁移**（且 8855 六表无课表/考勤/互动/OTA/录音表，须扩表或保留旧库）。

**协议层**：被控端不改代码**能连上** 8855（同为 v1 双认信封、10s 心跳/30s 超时、`instruction{action,params}+id` 同形），前提是给 8855 配同款静态 `AGENT_TOKEN`。但 register 回执字段不匹配（8855 缺 `latestVersion`/`role`/`server`，端侧 `ota_update.cpp:111`、`main.cpp:2688,2712` 要读），receipt 不落库不补发，且同源 HTTP 推导会随 `STE_QT_WS_URL` 一起指向 8855（`main.cpp:1235-1262`、`recording_upload.cpp:21-26`、`ota_download.cpp:87-88`、`timetable_hub.cpp:35-36`）—— **连得上 ≠ 能用**。

**切换后立刻失效**：OTA 晋升与取包（部分）、课表批量下发与送达回执（无）、WebRTC 远控（无）、语音 voicehub（无）、录音回放（无）、通知推送（无）、绑定二维码（无）、屏幕广播/H264（部分）、设备事件日志（部分）、多租户（部分）。

**原文依据**：`Stelarith-admin/README.md:5,105,143`、`Stelarith-admin-server/README.md:5-8,14,124-135` 明写「并存第一原则、不迁移、不切流、不改现役代码」「不碰生产」「真被控端端到端未做」。→ **8855 从设计上就不是可切流替代品**，切它等于把它重写成第二个 8788。

---

## 2. 三个方案（请裁决）

| | 做法 | 代价 | 断网/重装 | 评价 |
|---|---|---|---|---|
| **A** | 不切。保留 8788 全量设备面，把 8855 的**分组 / RBAC 到设备级 / 定时自动化模型**抄进 8788 或做成独立管理 API，Web 后台走 8788 | 小 | 无 | 最稳，但 admin-server 仍不落地 |
| **C ⭐ 推荐** | **admin-server 只做「管理面后端」**：分组、权限、定时策略、审计、指令编排归它；设备接入 / WS / OTA / 公网入口仍归 8788；**两端共用一份设备真源**（8855 读 8788 的 class-room.db 或反向代理），Web 后台管理请求打 8855、设备指令由 8855 转 8788 下发 | 中（要定真源与转发边界） | 无 | 真正「走 admin」且零断网；承接希沃的分组/定时/权限/审计 |
| **B** | 用户原意：**硬切**。按 §3 顺序把 8855 补成完整云端，再切 ingress | **≈95 端点 + 3 WS + 6 任务 + 整库迁移 + 逐台改 agent.env** | **会**，除非双跑灰度数周 | 数周级工程，且先把公网与真源统一才谈得上切 |

**主持人建议 C**：用户要的是「走 admin」+「对标希沃」，C 让 admin-server 真正承担管理面（希沃那套分组/定时/权限/审计正好是它的强项），同时不炸已上线的设备与 OTA。B 不是不能做，但它是「重建第二个云端」，与「从零搭 Web 后台」是两件事，不该混在一批里。

---

## 3. 若选 B：拆除 / 重建顺序（S0–S8，不可跳步）

> 原则：**先地基翻新，再往上盖**。任何一步未完成，不许往下走（「不许在烂地基上叠补丁」）。

| 步 | 内容 | 完成判据 | 是否 Danger 0 |
|---|---|---|---|
| **S0** | 隔离环境双跑：另起 8855 实例（隔离端口 / 独立 DB / 假 uid），验证 register→指令→receipt 闭环 | 假 uid 全链路通，且 8788 零改动零重启 | 否（可立即开工） |
| **S1** | 补鉴权：注入 ticket verifier、站点 HMAC 短票、设备票、user-claims | 浏览器短票与设备票都能验通 | 否 |
| **S2** | 补 `/ws/viewer` + registerAck 6 字段 + 二进制帧中继 + 2 个同源 REST；**`/ws/tunnel*` 不补**（`cloud/tunnel.js:3-6` 明写模块已下线，2026-10-18 起远控走主 WS `vnc-data/h264-data`） | 帧级 diff 为 0；规格见 `加减归档-S1落地与S2规格-2026-11-07.md` §7 | 否 |
| **S3** | 补绑定 / 激活 / 设备身份 REST | 新机用现有安装包能装上进新云端 | 否 |
| **S4** | 补班级业务 29 个 `/api/class/*` + 课表下发与送达回执 | 现有回归全绿 | 否 |
| **S5** | 补 OTA：`/api/public/ota`、`/assets/*`（Range）、取包与渠道晋升 | 隔离设备能真升级 | 否 |
| **S6** | 补后台任务 6 类 + 数据迁移（五库 → 统一真源），**先定唯一真源** | 迁移前后设备/班级/课表/考勤/OTA 记录数一致 | 否（但数据不可逆，需备份） |
| **S7** | 双跑灰度：新设备指 8855、老设备留 8788，比对两侧状态一致 | N 台灰度无差异 ≥ 一个完整周 | **是**（开始动终端） |
| **S8** | 切 ingress `control.*` 8788→8855 + 逐台改 `agent.env` / `viewer.env` / `ota.json` url | 公网全链路自验通过 | **是**（Danger 0，需单独书面授权） |

⚠️ `add-cloud-ingress.ps1:152-155` 明写切地址须**同步改三处**：被控端 `agent.env`、管理端 `viewer.env`、`ota.json` 的 url；`AGENTS.md:91` 要求改前先报且新路由排在通配规则之前（当前备份 version 28 的 catch-all 是 `http_status:404`）。

---

## 4. 隔离验证方案（S0，零风险，授权后可立即跑）

- 用**受管 Python**（`C:\Users\Administrator\.workbuddy\binaries\python\versions\3.14.3\python.exe`）写脚本，脚本全文先给用户过目、批准后再跑。
- 独立端口（非 8788/8855/8090）、独立临时 DB、独立临时 `.env`，**不读生产令牌值**。
- 假 uid `tt-admin-s0-1` / `tt-admin-s0-2` 同班注册 → 发 `instruction` → 收 receipt → 断言字段齐全。
- **不重启、不 kill 任何在跑服务**；验完只结束自己起的那一个进程，临时产物清理并报告。
- 反向验证：故意去掉 registerAck 的 `latestVersion`，断言必须变红（防假阴性）。

---

### 4.1 S0 实跑结果（2026-11-07 19:3x · **PASS**）

> 用户 19:21 豁免业务风险后，S0 当轮直接开跑，**真起了服务**，不是以报告代替实证。

- 编排脚本：`C:\Users\Administrator\AppData\Local\Temp\s0_verify.py`（受管 Python 3.14.3，自包含、可重跑）。
- 隔离环境：副本 `%TEMP%\s0-admin-20261107-193451`（`cp -r` 含 node_modules，**原件未动**）、`18855@127.0.0.1`、`db=memory`、假 uid `tt-s0-1` / `tt-s0-2`、同 `classCode=s0-class`、自造假令牌。`config.js` 支持 env 覆盖端口 ⇒ 副本零改 `.js`，仅新建副本内 `.env` / `s0_ws_probe.mjs` / `s0-server.log`。
- **正向 PASS 12 / FAIL 0**：两台 registerAck(`type:registered, heartbeatMs, timeoutMs, uid, classCode, latest:null`)、`instruction-ack{sent:1}`、agent 收 `instruction{action:ping, params.seq:7, id:s0-cmd-001}`、receipt `{id:s0-cmd-001, uid:tt-s0-1, ok:true}`、`/health.agentList=['tt-s0-1','tt-s0-2']`。
- **反向 PASS 0 / FAIL 2**（与正向共用同一断言函数，token 改为 `S0-WRONG-TOKEN`）→ 服务端 `error{BAD_TOKEN, AU1002, close:4004}`。正向非恒真，假阴性已排除。
- **插曲如实记账**：首轮「探针结束后复查 agentList」因 `terminate()` 关连接导致设备下线而误判 FAIL；已把复查移到探针在线时刻并新增服务端注册表断言（判据更严），重跑 PASS。属测试设计问题，非产品缺陷。
- 边界核对：工作区既有文件 **0 改动**；8788 仍 ESTABLISHED、未重启 / kill 任何服务；自起进程 pid 35336 已结束、18855 已释放；副本留在 TEMP 未清理（非工作区）。
- 未验证：真机 C++ 被控端、二进制帧(H264/JPEG)、REST 六表 / JWT / 跨租户、PG/Redis 真库、心跳超时踢线、生产令牌与 ingress。
- **S1 起点**：在同一副本注入 ticket verifier，用站点 `CLOUD_VIEWER_SECRET` 同款 HMAC 短票验通；仍隔离、零工作区改动。

### 4.2 S1 实跑结果（2026-11-07 19:5x · **PASS**）

- **算法对齐（站点 ↔ 8788 逐字一致）**：票 `v1.<expMs>.<uidB64url>.<nonce>.<sig>` 五段；payload = 前四段点拼；`sig = HMAC-SHA256(secret).update(payload).digest('base64url')`；验签先比长度再 `timingSafeEqual`；TTL 120000ms，`Date.now() > exp` 判过期。依据：站点 `src/lib/server/cloud-ticket.ts:12,23-30`、`admin/console/mobile/ticket/+server.ts:19`；8788 `Stelarith-cloud/src/ticket.js:53-89`（`index.js:935` 为 REST 调用点）。
- **注入真实链路**：副本 `src/config.js` 加 `setTicketVerifier` 等价验签、`src/rbac/middleware.js:44-49,79-103` 打通 `verifyAgentTicket → authenticateAdmin → WS/REST`。**不是写独立函数自验自**，走的是产品代码路径。
- **正向 PASS 5 / FAIL 0**：两 uid 的 `/ws/admin` 首帧 `auth{ticket}` 均收 `admin-ready`；REST `GET /api/devices` 带 `Bearer <ticket>` 返 `200 {"ok":true,"devices":[]}`；日志 `mode=ticket`。
- **算法逐字节对齐 PASS 3 / FAIL 0**：同 payload + 同 secret，脚本 `mint()` 与 `cloud-ticket.ts:28-30` 抽取实现签名一致 `BNHIIde5F00sKOvVOWbQZE9TZP_mHIjAhXFOifYjwKY`，且副本 verifier 验通该票（闭环）。
- **反向 3 场景 × 2 路径 = 6 条断言全红**（PASS 0 / FAIL 6，复用正向同一断言函数）：错签 →「票据签名不对」、过期票 →「票据已过期」、篡改 payload →「票据签名不对」；WS 收 `error` 帧、REST 均 `401`。
- 脚本 `C:\Users\Administrator\AppData\Local\Temp\s1_verify.py`（受管 Python，可审阅可重跑，每次 `cp -r` 新副本 `s1-admin-<ts>`）；隔离 `18855@127.0.0.1` / `db=memory` / 假 secret `s0-test-secret`；env 剔除全部 `ADMIN_*`/`CLOUD_*`，**未读生产 `CLOUD_VIEWER_SECRET` 值**；WS 用副本现成 `ws` 包，未联网装依赖。
- 边界：工作区既有文件 **0 改动**（`git status -- Stelarith-admin-server` 为空）；未重启 / kill 任何服务；自起 pid 10340 已结束、18855 已释放。
- 未验证：生产密钥值、新票 JSON claims(RBAC scopes) 分支、站点真实 `ticket` GET 端到端；现役 8788/8090/8855 零交互。
- **S2 起点（已于 20:0x 更正）**：补 `/ws/viewer` + registerAck 6 字段 + 二进制帧中继 + 2 个同源 REST；**`/ws/tunnel*` 不补**（`cloud/tunnel.js:3-6` 明写模块已下线）。S0 已证 8855 回执缺 `latestVersion`/`role`/`server`。完整规格见 `加减归档-S1落地与S2规格-2026-11-07.md` §7。S1 verifier 补丁落真身已于本轮完成，见该归档 §2。

---

## 5. Danger 0 二次授权清单（逐项，缺一不可）

1. 改 Cloudflare 隧道 ingress（决定谁上公网，`AGENTS.md:91` 要求改前先报）。
2. 改现役 8788 代码或重启云端进程。
3. 逐台改已装机设备 `C:\Program Files\Stelarith\agent.env` 的 `STE_QT_WS_URL`。
4. 轮换 / 成对修改 `CLOUD_WS_TOKEN`、`CLOUD_VIEWER_TOKEN`、`CLOUD_VIEWER_SECRET`。
5. 正式切流量（8788 → 8855）。
6. 数据迁移写生产库（须先备份并验证可回滚）。

**共享触达点在范围内**：隧道 ingress（`AGENTS.md:91`）、云端令牌（`:93`）。不在范围：命名规范（`:92`）、`D:\Stelarith\_deploy\`（`:94`）。

---

## 6. 未验证项（如实）

1. 8855 生产运行态是否注入同款 `CLOUD_WS_TOKEN` / ticket verifier、cloudflared 是否给它配了回源 —— 只读无法核实。
2. 装机现场 `agent.env` 实际值；仓库内只找到 env / agent.env / 设置页三处写入点，**未找到 OTA 下发「改 WS URL」的通道**。
3. 69 个 action 在 8855 仅验 `instruction-ack.sent>=1`（路由找到在线设备），真执行与回执内容未测；二进制帧是否覆盖生产 H264 亦未验。
4. 端点总数按「路径+方法」口径，通配静态各计 1；`/api/repairs/:id` 与 `/api/class/attendance` 具体 method 未逐行核。
5. 8855 Fastify 对 OPTIONS 默认 404 未实测（本轮未发任何请求）。
6. `hooks.server.ts` 全文 191 行**未出现** `PUBLIC_CLOUD_WS_URL` / 8788 —— 站点地址点在 `src/lib/server/broadcast.ts:69-80,95-97,106,127,163,494`、`downloads.ts:15,29` 等 13 个文件，别按旧记忆改错地方。

---

## 7. 本轮账

- 新增文件：仅本文（`ai-docs/切admin-server-范围与顺序清单-2026-11-07.md`）。
- 修改文件：无（18:12 的 §9 裁决修订在上一轮已落 `Web后台选型与三端改造方案-2026-11-07.md`）。
- **零 git commit、零回滚、零服务启停、零 Cloudflare 写操作、零跨线写入。**
- 三路子代理全程只读。
- WEB-00（同步裁决到 AGENTS.md / 指挥台）**暂缓**：方向仍在变动，等 B/C 定案后一次性回写，避免真源被反复改写。
