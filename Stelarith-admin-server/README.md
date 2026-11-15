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


### 第四批（2026-11-14 · 用户点单「搭建完善数据库和开发者后台」）

用户同时点明「你快做底层，我现在正在迁移 UI」⇒ **本批只做后端，一行 QML / 前端页面都不碰**。
`src/` 下 7 个 M 文件（config.js / gateway/* / rbac/middleware.js / rest/routes.js /
router/index.js / scheduler/engine.js）是他线 WIP，按 AGENTS §2 一律不碰；
新能力全部落在**干净文件 + 新增文件**，装配点只在 `server.js`。

#### 为什么换默认后端

此前 `createStore()` 无 DSN 时全走 `MemoryStore`：进程一重启，设备 / 班级 / 申请 / 审计
全部归零。它适合冒烟，不配叫数据库。`node:sqlite` 是 Node 内置（本机 v24.14.0 /
SQLite 3.51.2 实测：WAL / RETURNING / 复合 ON CONFLICT / VACUUM INTO / 只读连接全通），
零外部依赖，与「单机即生产、不装 PG 服务」不冲突。于是分层：

```
PG（配了 DSN 且连上） → SQLite（默认真库） → Memory（打不开才降级，大声报日志）
```

业务代码零改动：都只依赖 `StoreAdapter` 契约。

#### 【改动清单】

| 文件 | 行数 | 职责 |
|---|---|---|
| `src/store/sqlite-schema.sql` | 141 | 新增。SQLite 方言 DDL：9 表（7 业务 + events + schema_meta）+ 索引 + 版本号 |
| `src/store/sqlite-adapter.js` | 418 | 新增。`SqliteStore` 全契约实现 + devXxx 诊断 + 只读 SQL 四道闸 |
| `src/store/index.js` | 144 | 改。`createStore()` 默认切 SQLite；新增 4 个导出（resolveDbFile / defaultDbDir / defaultBackupDir / delegateEventMethods） |
| `src/rest/dev-routes.js` | 157 | 新增。纯后端 API 组 `/api/dev/*`（用户裁决：不要 HTML 页面） |
| `src/server.js` | +6 | 改。装配 dev 路由 + 透出 `dbFile` + `close()` 收口真库句柄 |
| `.gitignore` | +2 | 改。`data/`（库文件 / WAL / 热备份）不入库 |
| `tests/dev-console.test.mjs` | 172 | 新增。真 HTTP + 真落盘 + 真重启集成测试 |
| `tests/store-sqlite.test.mjs` | 96 | 新增。适配器 / 委托 / 只读白名单单测 |
| 本 README 本章节 | — | 加减归档 |

**删除**：`public/dev-console.html`（曾写过一版自包含控制台页，用户明确「我不需要 HTML」⇒ 同轮删除，未提交、无历史）。`src/rest/routes.js` 等其他线 WIP **未动一个字节**。

#### 【行为差异】

1. **默认真持久化**：`node src/server.js` 现在在 `<admin-server>/data/admin.db` 建库（WAL）。重启后设备 / 班级 / 申请 / 自动化 / 事件都在；此前重启全空。
2. **事件流水落库**：`appendEvent` 此前在内存里（重启即丢），现统一写 `events` 表并保留最近 20000 条；`listEvents` 按发生顺序（旧→新）返回，与旧语义一致。
3. **在线态刻意仍不落盘**：重启前「在线」的设备重启后并不在线；落盘只会制造幽灵在线。`online / heartbeat / blacklist` 仍留内存。
4. **测试隔离**：`node --test` 子进程（`NODE_TEST_CONTEXT`）与 `tests/` 下直接跑的脚本自动用 `:memory:`，绝不污染真库。显式 `ADMIN_DB_FILE` 优先于该判据。
5. **配置项不进 CONFIG**：`config.js` 是他线 WIP，故新键在 `store/index.js` 直接读 env：`ADMIN_DB_FILE` / `ADMIN_DB_DIR` / `ADMIN_DB_DISABLE=1` / `ADMIN_DB_BACKUP_DIR`。待其收口后可搬进 CONFIG，行为不变。
6. **方言差异如实登记**：`TIMESTAMPTZ→TEXT`(ISO8601)、`JSONB/TEXT[]→TEXT`(JSON)、`BOOLEAN→INTEGER`。`enc()/dec()` 还原成 JS 对象/数组/布尔，业务层看到的形状与 MemoryStore 一致。SQLite 主键改成**含 school_id 的复合主键**（PG 版是裸 id）：同一 uid 可属不同租户、ON CONFLICT 目标唯一、每条 upsert 天然带租户。
7. **不强制 FK**：既有链路存在「设备先注册、学校后建」的合法路径。孤儿行由 `devHealth()` 的 `foreign_key_check` + 业务级 LEFT JOIN 报出来给人看，不静默拒写。
8. **只读 SQL 四道闸**：语法白名单 / `query_only=ON` / `trusted_schema=OFF` / 独立只读连接 + 行数上限。纵深防御：每层都假设上一层已被绕过。
9. **鉴权**：全部 `/api/dev/*` 要求 `tenantBypass`（静态系统令牌）。JWT / 站点票据的人的身份一律 403 —— 自由 SQL 一旦放行，租户过滤拦不住 `SELECT * FROM users`。
10. **热备份**：`VACUUM INTO` 出一致快照，不停写、不手工 checkpoint。WAL 模式下直接 `cp admin.db` 会拿到缺最近事务的副本，故不用。

#### 【验证证据】

| 项 | 命令 / 结果 |
|---|---|
| 全量单测 | `npm test` → **59 项 / 58 pass / 0 fail / 1 skip**（原 53 + 租户闸 6） |
| 端到端冒烟 | `node tests/smoke.mjs` → **33 通过 / 0 失败**（此前 27/3 的三条欠账本批收口） |
| 独立部署自检 | `python scripts/check-deployment.py` → **18 通过 / 0 失败**；`python scripts/start.py --check --strict` 在无生产令牌时按预期 **exit 2** |
| 独立部署演练 | `python scripts/standalone-drill.py` → **20 通过 / 0 失败**：真实进程 + 文件库 + 异库反向 + 同库重启不丢 + 默认备份目录 + 热备份 + 删库恢复 + 恢复后 integrity ok |
| 真 HTTP 集成 | `tests/dev-console.test.mjs` → **1/1 PASS**：鉴权（401/403）、meta/schema/stats/health、表浏览租户过滤、8 类写/多语句 SQL 拦截、JSON 形状还原、热备份、**关服务→重开→HTTP 回读磁盘行** |
| 适配器探针 | 35 条断言全绿：全契约往返、复合 ON CONFLICT、bind 改绑、事件落库、7 种写拦截、VACUUM INTO、**重启不丢** |
| 反向验证 | SQLite `before=true after=true` vs Memory `before=true after=false` ⇒ **PASS**（证明「重启不丢」不是恒真断言） |
| 门禁 | 从根仓根跑：structural / qml-no-network / ui-terms / ui-contract / action-manifest / agent-qml-deps / island-forms / island-metrics / island-tasks(112/0) / manifest-scope / plugin-island-gate(59/0) / plugin-ui-gate(97/0) / module-registry **全绿** |
| 默认库真落盘 | `createStore()` 日志 `SQLite 已就绪：…/data/admin.db（WAL，重启不丢）`，`kind()=sqlite`、`state===store` |

**过程中抓到并同轮修复的 3 个真缺陷**

1. **null-prototype 行**：`node:sqlite` 返回 `[Object: null prototype]`，`deepStrictEqual` 对普通字面量判不等、且无 `hasOwnProperty`。单测首跑暴露 ⇒ `q()/one()/devQuery()` 统一 `{...r}` 归一，杜绝形状漂移泄漏到 API 消费者。
2. **Redis 接管后审计全丢**：业务写的是 `state.appendEvent`，而 `RedisState` 没有事件方法 ⇒ 一配 `ADMIN_REDIS_URL` 就 TypeError、事件丢失。新增 `delegateEventMethods()` 把审计拨回结构化真库（Redis 只管实时态），并单测覆盖。
3. **门禁 cwd 假红**：3 个门禁从 `scripts/` 目录跑会因相对路径 ENOENT 报红；从**根仓根**跑全绿（112/0、59/0、97/0）。是跑法问题，不是代码回归。

**既有欠账收口（2026-11-15 第五批）**：`smoke.mjs` 原 27/3 的三条失败已逐条查清并修掉 —— ① OTA 断言写错字段名（真源码 `gateway/auth.js:59-64` 与端侧 `ota_update.cpp:111-118` 读的是 `latestVersion/updateUrl/updateSha256/updateNotes/updateMandatory`，不是 `latest`）；② 教师 JWT 两条 401 是冒烟没给 `ADMIN_JWT_SECRET`；③ 顺带抓到 `body.schoolId` 跨租户被静默改写成 A 校（非越权写，但违反 fail-closed），新增 `rbac/tenant-guard.js` preHandler 闸。`test-change-contract` / `test-file-size` 的红灯仍是基线之后的历史提交与他线超限文件，与本批无关。

#### 【未验证】

- **真机 / 生产未跑**：本机只跑了隔离端口（8856 / 18870 / 18871）与临时库文件，未碰现役 8788，未重启任何在跑服务，未改 OTA / ingress。
- **PG / Redis 真链路仍未验**：本机未装服务，`delegateEventMethods` 只做了纯函数单测，没有真连 Redis 跑一遍。
- **并发压测未做**：WAL 单写多读是设计前提，未做 60 间教室 / 几百台设备的并发写入实测。
- **库文件可被本机任何进程直接改写**：这是单机部署的物理事实，本后台不假装提供了数据库级访问控制；要真正的多用户隔离需上 PG + 独立账号。
- ~~备份未做恢复演练~~ **已收口**：`scripts/standalone-drill.py` 真做「热备份 → 删 admin.db/-wal/-shm → 快照放回 → 重启 → HTTP 回读 → integrity ok」，20/0。

#### 开发者后台 API 一览（纯后端，UI 由产品前端自行对接）

| 方法 | 路径 | 作用 |
|---|---|---|
| GET | `/api/dev/status` | 后端 / 缓存 / 库文件 / 网关快照 |
| GET | `/api/dev/meta` | 表清单 + 行数 + SQLite 版本 |
| GET | `/api/dev/schema` | 实时表结构 + DDL 全文 |
| GET | `/api/dev/stats` | 页数 / 大小 / 完整性 / 事件分桶 |
| GET | `/api/dev/health` | 完整性 / 外键 / 业务孤儿行 |
| GET | `/api/dev/tables/:table` | 白名单表浏览（带租户条件） |
| POST | `/api/dev/query` | 只读 SQL（四道闸） |
| GET | `/api/dev/events` | 审计流水 + 分桶 |
| POST | `/api/dev/backup` | VACUUM INTO 热备份 |
| GET | `/api/dev/backups` | 已有快照清单 |

行业依据（设计取舍，非装饰）：**纵深防御**对应 PostgreSQL 的只读副本 + `SET TRANSACTION READ ONLY`；**VACUUM INTO** 对应 `pg_basebackup` 的单机形态；**复合主键带租户列**是「隔离靠表结构，不靠调用方自觉」；**在线态不落盘**对应 ftop 的 `unavailable, never zero` —— 没有读数就说没有，不编一个 0。

### 第五批（2026-11-15 · 用户点单「你把后端搞好先」）

把「搞好」收敛成一句可验证的话：**后端能在隔离实例里独立起、关键链路实测通、已知失败有明确结论**。不换栈、不重写、不产 HTML、不碰生产 8788、全程 Python 读写与校验（m30311）。

#### 【改动清单】

| 文件 | 动作 | 内容 |
|---|---|---|
| `src/rbac/tenant-guard.js` | 新增 28 行 | `tenantGuard(req)` 纯函数 + `installTenantGuard(app)`：在 `preHandler`（body 已解析）补跨租户 body 闸。为什么必须补：Fastify `onRequest` 阶段 `req.body` 恒空，原 TenantMiddleware 只看得到 query；body 里写别的 `schoolId` 会溜过再被 `schoolOf()` 静默改写成自己的租户 |
| `src/server.js` | +4 行 | 装配 `installTenantGuard(app)`。`middleware.js` / `routes.js` 是他线 WIP，按 AGENTS §2 一行不碰 |
| `src/store/index.js` | +8 行 | `defaultBackupDir()` 真正读 `ADMIN_DB_BACKUP_DIR`（相对路径按 admin-server 根解析），此前只在注释里写了这个键 |
| `tests/smoke.mjs` | +36/−6（净 +30） | 顶层 await 动态 import 前注入 `ADMIN_JWT_SECRET` 等隔离 env；OTA 断言改对齐端侧 5 键；JWT 补 `device:write`；新增 body 跨租户 403 与同租户放行两条断言 |
| `tests/tenant-guard.test.mjs` | 新增 30 行 | 6 条纯单测：跨租户 / 别名 / 同租户 / 空 body / 系统身份 / 公开路径 |
| `scripts/start.py` | 新增 54 行 | 独立部署启动器：解析 `.env` 注入环境（已存在的宿主变量优先），`--strict` 拒 dev 默认令牌，`--check` 只自检不启进程。**为什么需要**：`config.js` 在模块评估期读 `process.env`，服务自身不加载 `.env`，而 `.env.example` 让用户复制为 `.env` 填值 —— 没这层填了不生效 |
| `scripts/check-deployment.py` | 新增 63 行 | 18 条静态就绪断言：18 个配置键齐全 / 端口不是 8788 / 文件库 / 备份目录可配 / 闸已装 / PM2 单实例 / 无跨实例控制通道 / 无硬编码 64 位令牌 |
| `scripts/standalone-drill.py` | 新增 168 行 | 真实 `node src/server.js` 进程、隔离端口 18892 与 `D:/Stelarith/_demo/standalone_root`：建租户→班级→设备→热备份→异库反向→同库重启不丢→删库→快照恢复→HTTP 回读→integrity ok |
| `.env.example` | 26 行重写 | 补齐 18 个键、写明「由 `start.py` 注入」、删掉「自动回落内存」这句过时话（默认已是 SQLite 真库） |
| `package.json` | +3 scripts | `start:env` / `test:deployment` / `test:standalone` |

#### 【行为差异】

- **显式跨租户声明不再静默改写**：A 校老师 POST `/api/devices` 带 `schoolId=school-B` 现在 403；同租户声明照常 200。此前返回 200 但把行写进 A 校（不是越权，是「调用方说错了却不告诉他」）。
- **OTA 断言对齐真源码**：并存期 5 个升级字段全 `null` =「没发布过版本」，不是「已是最新」；端侧 `ota_update.cpp:111-118` 读的就是这 5 个，不读 `latest`。
- **独立部署不再是纸面配置**：`.env` 有人读、缺生产令牌会拒绝、备份目录可指定、库能重启不丢、删库能恢复。
- **生产 8788 零改动**：全部在 8855/8856/18892 隔离实例与隔离库目录完成，未重启任何在跑服务。

#### 【验证证据】

- `npm test` **59 项 / 58 pass / 0 fail / 1 skip**（原 53 + 租户闸 6）。
- `node tests/smoke.mjs` **33 通过 / 0 失败**（上一批 27/3 → 本批 33/0；三条失败逐条有结论，没有靠改断言掩盖）。
- `python scripts/check-deployment.py` **18/0**；`python scripts/start.py --check --strict` 无令牌 **exit 2** 按预期拒绝。
- `python scripts/standalone-drill.py` **20/0**，含异库反向（换库看不到演练设备）、默认备份目录与恢复后 `integrity ok`。
- `node --check` 6 件 JS / `python -m py_compile` 3 件脚本全 0。

#### 【未验证（如实）】

- PG / Redis 真链路未跑（本机未装服务），`delegateEventMethods` 仍是纯函数单测。
- PM2 未装，`ecosystem.config.cjs` 未实跑 `pm2 start`。
- 60 间教室 / 几百台设备并发压测未做；`STORE_STRICT=1` 下「真库打不开」的运行时分支未造坏盘实测。
- 备份不加密 / 不异地 / 不定时；恢复要人工把快照文件放回 `admin.db`。
- 生产 8788 与现役被控端未重启，本批所有改动只在新线隔离实例生效。

#### 【下一步（待点单）】

1. 真机独立装一份（不是隔离目录），走 `start.py --strict` + 正式 `.env`。
2. PG + Redis 真链路压测 / 60 班并发写入。
3. 备份加密、异地、定时器与保留策略。
4. 他线 UI 收口后，产品前端对接 `/api/dev/*`。


### 第六批（2026-11-15 · 用户 m30600「五项未验证」点单）

把上一批结尾列的五个「未验证」逐条做成**可复跑的演练**，全部在隔离端口 / 隔离目录 / 隔离服务实例里跑，
不碰现役 8788、不重启任何在跑服务、不注册任何生产计划任务。过程中抓到并修掉 2 个真缺陷。

#### 【改动清单】

| 文件 | 动作 | 内容 |
|---|---|---|
| `src/server.js` | 改 | **修真缺陷**：PM2 fork 模式下 `process.argv[1]` 是 pm2 的 `ProcessContainerFork.js`，原 `isDirect` 判据恒 false ⇒ 进程 status=online 却从不 listen（PM2 演练首跑抓到：端口 10 秒内始终不响应）。补 `process.env.pm_exec_path` 判据。另 `close()` 改 `await store.close()` + `await state.close()` |
| `src/store/pg-adapter.js` | 改 | **修真缺陷**：`appendEvent` 原为 `await this.q('SELECT 1')` 空转、`listEvents` 恒 `[]` ⇒ 一配 `ADMIN_PG_DSN` 就等于审计全丢。改为真写 `events` 表 + 同 SQLite 的「倒序取 N 再正序返回」+ 保留 20000 条；新增 `async close()` |
| `src/store/schema.sql` | +26 行 | 补 `events` 表（`seq BIGSERIAL` / `at BIGINT` / `school_id` / `class_id` / `kind` / `payload JSONB`）+ 三索引；六表定义一个字节没动 |
| `src/store/redis-adapter.js` | +7 行 | 补 `async close()`：`quit()` 失败再 `disconnect()` |
| `scripts/backup-vault.mjs` | 新增 255 行 | 备份加密 + 异地副本 + 定时语义。零第三方依赖（`node:crypto` 的 scrypt + AES-256-GCM）；`.vault` = 一行 JSON header（无明文，只含盐/iv/tag/摘要）+ 密文；`--remote-dir` 与 `--sink <esm>` 两种投递；`--schedule/--cycles/--interval-ms` 只演练定时**语义**，不注册 Windows 计划任务 / PM2 cron / systemd timer |
| `scripts/backup-vault-drill.py` | 新增 | 33 条断言：加密→异地→解密字节回读、与明文备份脚本接得上、错口令 / 篡改密文 / **改 header 摘要** 三种失败、缺口令拒绝且不回落默认值、可插拔 sink、保留策略 |
| `scripts/install-standalone-drill.py` | 新增 | 29 条断言：从 **git HEAD blob** 重建安装树（不带他线 WIP）→ 叠加本批 4 文件 → `.env` 强随机令牌 → `start.py --check --strict` → 起服 → 写业务 → 热备份 → 删库 → 快照恢复 → 重启回读 |
| `scripts/load-drill.py` | 新增 | 21 条断言：60 班 × 5 台 = 300 设备、32 并发、三阶段共 960 请求；断言零 5xx、只读 SQL 每次看到 300 行、审计里 `local-token` 与 `dev:query` 各 ≥300 |
| `scripts/pm2-drill.py` | 新增 | 21 条断言：pm2@7.1.2 装进 `_demo/_pm2_home`（不进仓库依赖）、`PM2_HOME` 隔离、start/jlist/restart/日志/delete/kill 全链，断言 `/health` 真 200 |
| `scripts/pg-redis-drill.py` | 新增 | 33 条断言：隔离 PG(25432) + 隔离 Memurai(26379) → `tests/class-apply-pg.test.mjs` 真跑 → PG+Redis 同时接管 → 裸 RESP 查 `online`/`heartbeat` → `psql` 直查设备行与 `events` 行 → STRICT 坏 PG 拒绝启动 / 非 STRICT 回落 SQLite |
| `scripts/check-deployment.py` | 18→27 条 | 补：五个演练脚本存在、`pm_exec_path` 判据在、`await store/state.close()` 在、PG `appendEvent` 真写 `events`、PG 有 `close()` |
| `package.json` | +5 scripts | `test:install` / `test:load` / `test:pm2` / `test:pgredis` / `test:vault` |
| 本 README 本章节 | — | 加减归档 |

#### 【行为差异】

- **PM2 下终于真的监听**：此前 `pm2 start` 后进程 `online`、日志正常、端口不响应 —— 是判据 bug，不是 PM2 配置问题。
- **配了 PG 不再丢审计**：`events` 表落地，`GET /api/events` 的 `local-token` 审计能用 `psql` 直查到真行（不是看接口自证）。
- **备份可加密可离机**：`backup.mjs` 出明文快照 → `backup-vault.mjs` 加密成 `.vault` → 投本地别的目录或自定义 sink。密钥只从 env / 口令文件读，**没有默认口令**，缺了就拒绝执行。
- **定时只是演练语义**：`--schedule` 在进程内串行跑 N 个周期，进程退出即停。生产真定时仍由学校自己的计划任务 / cron 决定，这批故意不接管。

#### 【验证证据】

| 项 | 结果 |
|---|---|
| 备份加密 | `python scripts/backup-vault-drill.py` → **VAULT PASS 33 / FAIL 0** |
| 并发压测 | `python scripts/load-drill.py` → **LOAD PASS 21 / FAIL 0**；960 请求 p50=59.0ms p95=76.8ms max=80.4ms；阶段耗时 班 0.07s / 设备 0.29s / 令牌 0.67s / SQL 0.59s |
| PM2 | `python scripts/pm2-drill.py` → **PM2 PASS 21 / FAIL 0**（修 `pm_exec_path` 前是 19/2） |
| PG + Redis 真链路 | `python scripts/pg-redis-drill.py` → **PGR PASS 33 / FAIL 0**；含 `class-apply-pg.test.mjs` 真跑 exit 0 |
| 真机独立装一份 | `python scripts/install-standalone-drill.py` → **INSTALL PASS 29 / FAIL 0** |
| 回归 | `npm test` **59 项 / 58 pass / 0 fail / 1 skip**；`smoke.mjs` **33/0**；`check-deployment.py` **27/0**；`standalone-drill.py` **20/0** |
| 反向验证 | A 去掉 `pm_exec_path` 判据 → PM2 19/2 红；B `appendEvent` 改回空转 → PGR 31/2 红；C 去掉 `plainSha256` 校验 → VAULT 30/3 红；三者 `try/finally` 按字节恢复后全绿 |

**抓到并同轮修掉的 2 个真缺陷**

1. **PM2 下 online 但不监听**（`src/server.js`）：`argv[1]` 在 pm2 fork 容器里是 `ProcessContainerFork.js`，`isDirect` 恒 false。补 `pm_exec_path` 后 `/health` 才 200 —— 「配置看起来对、进程看起来活、服务实际不可用」，只有真起一次 PM2 才暴露。
2. **PG 后端审计静默全丢**（`src/store/pg-adapter.js`）：`appendEvent` 是 `SELECT 1` 空转、`listEvents` 恒 `[]`。补真 `events` 写入后 `psql` 能查到 `local-token` 行。

**演练本身踩到并写进脚本注释的三个坑**

- **`pg_ctl` 不能用 PIPE 收输出**：它 fork 的 `postgres` 继承 stdout/stderr，`subprocess.run(capture_output=True)` 会一直等 —— 必须重定向到文件（`run_pgctl()` 就是干这个的）。
- **Redis 在线态是 fire-and-forget**：`registry.addAgent` 调 `state.setOnline` 但没 `await`；下线时 `removeAgent` 会 `setOnline(uid, null)` ⇒ `hdel online`。断言必须在**连接存活期间**轮询 `HGET`，先跑完客户端再查永远为空。
- **`start.py` 是父进程、node 是子进程**：只 `terminate()` 父进程会留下 node 继续持有 `admin.db`，Windows 上表现为删库 `WinError 32`。改 `taskkill /T /F` 整棵树收掉 + 删除带重试窗口。

#### 【未验证 / 已知边界（如实）】

- **生产 8788 与现役被控端仍未重启**（AGENTS §2 铁律 4）：本批全部在隔离实例完成。
- **PG 主键与静态令牌回落的交点**：`devices` 表主键是裸 `id`（`UNIQUE(school_id,id)` 只是附加唯一），静态令牌注册时 `schoolId` 回落 `tn_default`；若该 uid 已属别的租户，`ON CONFLICT(school_id,id)` 不匹配、`DO UPDATE` 走不到，**行不会被改写也不会新增**。演练里如实断言「只有一行、且没被改成别的租户」并打印 `[note]`。这是既有两条策略的交点，不是本批引入；消除它要先定「同一 uid 能否跨租户」——那是产品裁决。
- **备份没加密到对象存储**：`--sink` 只是接口，仓库没有 S3/OSS 实现；也没有真定时器接管。
- **并发压测是单机单进程**：960 请求 / 32 并发 / p95 77ms 只代表本机 SQLite，不代表几百台真机经公网 RTT 的表现。
- **PM2 只验单实例 fork**：多实例需先把连接注册表搬到 Redis，`instances: 1` 是刻意约束。
- **PG/Redis 演练跑完即停**：隔离库与进程在脚本结束时清掉、不留常驻；重跑约 2-3 分钟。

#### 【下一步（待点单）】

1. 按 `stelarith-deploy` SOP 重启生产 8788 与本批涉及的端侧（需点单 + 停机窗口）。
2. 决定「同一 uid 能否跨租户」：影响 PG 主键设计与静态令牌回落语义。
3. `--sink` 接真对象存储（需先选型与凭据）。
4. 他线 UI 收口后由产品前端对接 `/api/dev/*`。

## 七、未验证 / 边界

- ~~**PG / Redis 真库链路未验**~~ **已收口（第六批）**：`scripts/pg-redis-drill.py` 在隔离 PG 25432 +
  隔离 Memurai 26379 上真跑 33/0，含 `tests/class-apply-pg.test.mjs`、裸 RESP 查在线态、`psql` 直查
  `devices`/`events` 行、`STORE_STRICT=1` 坏 PG 拒绝启动、非 STRICT 回落 SQLite。
- ~~**PM2 未装**~~ **已收口（第六批）**：`scripts/pm2-drill.py` 21/0，实跑 start/jlist/restart/delete/kill，
  并由此抓到「online 但不 listen」的 `isDirect` 判据缺陷。
- ~~**PTY/WS 长稳压测未做**~~ **部分收口（第六批）**：`scripts/load-drill.py` 21/0（60 班 / 300 设备 /
  32 并发 / 960 请求 / p95 77ms），但仍是单机单进程，不代表几百台真机经公网 RTT。
- **同一 uid 能否跨租户仍未定**：PG `devices` 主键是裸 `id`，静态令牌注册回落 `tn_default`；
  uid 已属别的租户时既不改写也不新增（演练打印 `[note]` 如实标出）。这是产品裁决，不是代码 bug。
- **设备票 verifier 未注入**：`setTicketVerifier(fn)` 是运行期接口，现役被控端用
  静态令牌即可握手；站点短票据接入需单独落地。
- **真 H264 隧道未接**：现役 H264 走 `/ws/tunnel` 与 TCP 闪传，本服务只保证
  信令 WS 上的二进制帧零拷贝透传；隧道链路需按裁决后续单独评估。
- **未接公网**：无 ingress / cloudflared 规则变更，仅本机 8855 可访。
- **备份加密只到本地 / 自定义 sink**：`scripts/backup-vault.mjs` 用 scrypt + AES-256-GCM 加密并支持
  `--remote-dir` / `--sink <esm>`，但仓库里没有 S3/OSS 实现，也不注册任何定时器（`--schedule`
  只在进程内演练周期语义）。生产定时仍归学校自己的计划任务。
