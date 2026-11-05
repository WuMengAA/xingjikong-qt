# Stelarith Admin Server

星集控**新后端**（用户 m07138 / m07196 点单「后端一步到位、别造成瓶颈」）。

> **并存关系（第一原则）**：本服务与现役生产 `Stelarith-cloud`（本机 8788 /
> `control.245959623.xyz` 回源，承载已上线 OTA / 绑定 / 课表 / 多租户）**并存**。
> 不迁移、不切流、不改现役代码。裁决见会话记录（两轮 ask_user_question）。
> 新后端只服务新 `admin` 管理端；被控端协议保持现役不动。

## 一、为什么这样设计（load-bearing 决策）

| 决策 | 依据 |
|---|---|
| 另起新工程，不重构现役云端 | 现役云端在生产跑，重构风险不可控；并存可灰度 |
| PG / Redis **只留适配层接口**，服务不装 | 单机即生产（cloudflared 回源 8788）、内存 ~15GB、D 盘紧张。配了 DSN 且能连上才用真库，连不上静默回落内存实现；`ADMIN_STORE_STRICT=1` 才拒绝降级启动 |
| cron 自己写、不引 node-cron | 5 段 Vixie 解析约 60 行，零依赖即可单测；bullmq 依赖 Redis 服务，只留 `BullMQAdapter` 接口，启用不了**明确打日志**而不是假装成功 |
| 端口默认 8855 | 实测 8790 落在本机 Windows/沙箱 TCP 排除段（`bind EACCES`）；8851+ 可绑。端口是配置项，不是协议的一部分 |
| 二进制帧**不解析、零拷贝** | 现役被控端上行是 v1 frame 头 + JPEG（`mime=image/jpeg`），真 H264 走 `/ws/tunnel` 与 TCP 闪传。只解 3 字节头 + JSON header 用于路由，payload 一律原 Buffer 直转 ⇒ 天然兼容未来 `mime=video/h264` |

## 二、五模块骨架（对照用户方案）

| 模块 | 文件 | 职责 |
|---|---|---|
| ① 连接网关 | `src/gateway/{registry,auth,heartbeat,index}.js` | `/ws/agent` 兼容现役被控端握手（v1 信封 + 旧扁平双认、设备票/静态令牌、握手限流、超时 4002）；`/ws/admin` 新管理端 auth（超时 4006）；agentMap/adminMap 注册表（同 uid 顶替旧连接，防僵尸 ws 收指令）；30s 心跳超时断线 + 广播 offline |
| ② 消息路由总线 | `src/router/index.js` + `src/protocol/{codec,frame}.js` | 下行 `instruction`（payload `{action,params}`，id 配对回执，**越权二次检查**不信任网关）；上行白名单原样转发；二进制帧零拷贝透传；subscribe 也过 `canAccess` |
| ③ 多租户 RBAC | `src/rbac/{identity,middleware,index}.js` | `AuthMiddleware` + `TenantMiddleware`；`sameTenant` 是唯一租户比较入口；`canAccess` 先同租户再看班授权；受限身份 `maskDevice` 剥 mac；六表每条 SQL 带 `school_id`(+`class_id`) |
| ④ 自动化调度引擎 | `src/scheduler/{cron,engine,bullmq-adapter,index}.js` | 每分钟 tick 扫 enabled cron 规则经 router 下发（租户由规则自身钉死）；条件触发「连续 N 次超阈值，中间低于阈值清零」；同分钟去重 |
| ⑤ 本地 API 网关配合 | `src/localgw/token.js` | `mintLocalToken` HMAC-SHA256 两段令牌，绑死单台设备 + 权限白名单（剔跨租户权限）+ 10 分钟过期；`verifyLocalToken` 校验签名/版本/过期/绑定/权限 |

配套：`src/rest/routes.js`（六表 GET/POST + `/api/instructions` + `/api/local-token` + `/api/events`）、`src/store/`（六表 schema + Memory/PG/Redis 适配器）、`src/server.js`（装配入口）、`ecosystem.config.cjs`（PM2 骨架，本机未装 PM2 不强依赖）。

## 三、协议兼容（不造成瓶颈的关键）

`src/protocol/codec.js` **逐字对齐** `Stelarith-cloud/src/protocol.js`：v1 信封
`{v:1,type,id,ts,payload}` 与旧扁平 `{type,id,ts,...rest}` 双认；
`wrapOutgoing(peerV1,...)` 按对端是否发过 v1 决定回形状；
`registerAck` 一次给全现役被控端依赖字段（`heartbeatMs`/`timeoutMs`/`uid`/
`classCode`/`className`/`latest:null`/`updateMandatory:false`），v1 回 `registered`、
旧回 `registration-ok`。`src/protocol/frame.js` 的 `makeFrame` 与现役同形
`[1B v=1][2B BE headerLen][header JSON][payload]`。

## 四、跑起来

```bash
cd Stelarith-admin-server
npm install                       # fastify + ws；pg / ioredis 是 optional
node src/server.js                 # 默认 http://127.0.0.1:8855
curl http://127.0.0.1:8855/health
```

生产凭据走环境变量或密钥库（见 `.env.example`），**不写进仓库**。

## 五、验证证据（实跑，非推演）

| 项 | 结果 |
|---|---|
| 全文件 `node --check` | 0 语法错 |
| `node --test tests/*.test.mjs` | **31 通过 / 0 失败**（protocol 11 / rbac 9 / scheduler 8 / local-token 6 类断言） |
| `tests/smoke.mjs`（真起服务 + 真 WS） | **30 通过 / 0 失败**：现役被控端 v1 register → 管理端 auth/subscribe/instruction → 二进制帧（JPEG 与 H264 两种 mime 字节完全一致）→ REST 六表 → 跨租户隔离 → 本地令牌 → 事件流水 |
| `scripts/reverse-verify.mjs` | **5 通过 / 0 失败**：干净版全绿；四个坏版本（去掉 REST body schoolId 二次校验 / 初始设备表只查 tn_default / v1 回 registration-ok / 透传丢 payload）分别命中对应红断言 |
| 起服务 health | `db=memory cache=memory`，`/health` 返回 gateway/store/scheduler 快照 |

### 冒烟抓到并同轮修复的两个真 bug

1. **跨租户下发漏判**：TenantMiddleware 只看 `req.query/body.schoolId` 顶层，
   A 校老师带 `schoolId: school-B` 竟能 200 下发。修法：`/api/instructions`
   handler 对 body 声明的 schoolId **再判一次**，不依赖调用方自觉。
2. **系统身份初始设备表恒空**：`handleAdminHandshake` 只查 `tn_default`，
   系统身份 tenantId 为 null ⇒ 看不到真实租户设备。修法：系统身份遍历
   `store.listSchools()` 汇总，`devices` 主动请求同口径一并修。

### 反向验证的两个假阴性（写下来防重复踩）

1. 反向验证脚本**缺硬超时**：一次 WS 等待挂住会让整轮永久卡死（实测后台
   240s 无输出）。修法：`runSmoke` 加 25s `SIGKILL` 兜底。
2. smoke 的 `next()` 最初「等特定 type / 等长度相等」，坏版本让消息形状变了
   就超时退出，断言**根本没机会变红**（看不到 ✘ 行）。修法：收「任意首条
   消息」再断言内容 + `next()` 用**游标**只消费本次等待后到达的新消息
   （否则会命中上一条残留，干净版也假红）。

## 六、加减归档（2026-11-05）

**新增**（本工程全部文件，33 个）：`src/` 25 个、五组测试 5 个、反向验证 1 个、
`package.json` / `package-lock.json` / `ecosystem.config.cjs` / `.env.example` /
`.gitignore` / 本 README。**修改**＝无（全新工程）；**删除**＝无。
根仓四工程（cloud / control-qt / viewer-qt / shared-qml）一律未动。

### 第二批（2026-11-05 晚，配合新 `Stelarith-admin/` 验收）

**新增 2 个探针**：`tests/_acceptance_agent.mjs`（长期假被控端，v1 register + 5s 心跳，
uid=`class_demo_2028_01` / school-A / class-01）、`tests/_acceptance_ws.mjs`（L2 八条协议断言）。

**修改 2 个产品文件（真 bug，隔离验收抓到）**：
- `src/gateway/auth.js`：`handleAgentHandshake` 的 ctx 加 `store`，`registry.addAgent` 后
  `upsertSchool`（FK 前置）+ `upsertDevice(...)` 落设备表。原实现只写内存 `agentMap`
  + `state.setOnline`，**不落 store** ⇒ 现役被控端 register 后管理端 `devices` 与
  REST `/api/devices` 恒空。try/catch 记日志不阻断握手，注释写明「register 是设备发现
  唯一入口」。
- `src/gateway/index.js`：握手 ctx 传 `store: this.store`。

**验证**：`_acceptance.py`（在 `Stelarith-admin/`）**22/22 PASS**；本工程全测 31/31、
smoke 30/0、反向验证 5/0 零回归。**未验证**同 §七。

### 第三批（2026-11-06 · 用户 m08463 第 1 项「软件内显示更新日志」）

**新增 2 个文件**

| 文件 | 作用 |
|---|---|
| `src/changelog.js`（107 行） | 读 `Stelarith-cloud/ota-*.json` 的 `products.<product>.version/notes` + `ota-builds.json` 历史流水；`normalizeChannel()` 未知/空渠道归一 `stable`；`safeReadJson()` 坏文件返 null 不抛（端点不许 500） |
| `tests/_changelog_reverse.mjs` | 反向验证：干净版 0 失败 + 四个坏版本必须变红 |

**修改 2 个文件**：`src/config.js` 加 `OTA_DIR`（env `ADMIN_OTA_DIR`，默认空＝自动推 `../../Stelarith-cloud/`）；`src/rest/routes.js` 加 `GET /api/public/changelog?product&channel&limit`（放 `/api/public/` 前缀 ⇒ `rbac/middleware.js:82` 放行不鉴权；只读文件不碰 store ⇒ 不违反「handler 先取 schoolId」铁律）。

**不造第二套真源**：直接读现役 8788 用的同一份 `ota-*.json`；不 import 旧云端任何模块（并存纪律），只做「文件名映射 + 读文件」。

**验证（实跑）**：全测 **31/31** 零回归；`buildChangelog()` 直调 `latest=0.6.69-alpha.1` / notes 205 字符 / `realNL=8` / `count=6`；`tests/_changelog_reverse.mjs` **REVERSE PASS**（BAD-1 notes 不取 ⇒ 红 2；BAD-2 notes 吞换行 ⇒ 红 1；BAD-3 未知渠道回落 alpha ⇒ 红 3；BAD-4 绕过 normalizeChannel ⇒ 红 3）；新 admin 侧 `_acceptance.py` **28/28 PASS**。

**踩的两个坑（写下来防重踩）**

1. **未知渠道回落 alpha 是错的** —— 首轮反向断言直接红：`unknown='0.6.69-alpha.1'` 与 `alpha` 完全相同，等于用拼错的渠道名读到了最新未晋升版本、绕过晋升纪律。修法是 `normalizeChannel()` 归一 `stable`（与旧云端 `ota.json` 回落同口径），断言改成「`channel` 与 `latest.channel` 都是 stable」——比「版本号不等」更贴合语义，也不受发版影响。
2. **反向验证的补丁锚点必须唯一** —— 第一版 BAD-4 用单行锚点 `const ch = normalizeChannel(channel);`，在该文件命中 2 次（`latestFor` 与 `buildChangelog` 各一处），`patch()` 拒绝执行。改成带上一行的两行锚点后通过。

## 七、未验证 / 边界

- **PG / Redis 真库链路未验**：本机未装服务，`PgStore` / `RedisState` 只做了
  `node --check` 与 import 冒烟，没有真连库跑 SQL。`STORE_STRICT=1` 的拒绝启动
  路径未实跑。
- **PM2 未装**：`ecosystem.config.cjs` 是可直接用的配置，未实跑 `pm2 start`。
- **设备票 verifier 未注入**：`setTicketVerifier(fn)` 是运行期接口，现役被控端用
  静态令牌即可握手；站点短票据接入需单独落地。
- **真 H264 隧道未接**：现役 H264 走 `/ws/tunnel` 与 TCP 闪传，本服务只保证
  信令 WS 上的二进制帧零拷贝透传；隧道链路需按裁决后续单独评估。
- **未接公网**：无 ingress / cloudflared 规则变更，仅本机 8855 可访。
- **PTY/WS 长稳压测未做**：60 间教室 / 几百台设备是设计目标，未做并发压测。
