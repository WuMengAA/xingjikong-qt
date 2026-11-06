# Stelarith IDP · 独立认证服务（骨架）

> 2026-11-06 · 用户 m08464 / 裁决 `oauth_deliverable` = 「方案 + 落码骨架」
> 状态：**骨架已落地、已验证、未接公网**。登录页 / 同意页 UI 未做（用户裁决「等点单」）。

## 一、需求与边界（先说清不是什么）

用户裁决逐条：

- **双域名职责**（用户原话）：「oauth 用于 website（www.245959623.xyz）的项目应用和官方应用授权账号；而 login 用于 website 账号的登录和注册相关的内容」。
  - `oauth.245959623.xyz` = OAuth2 授权服务器（authorize / token / userinfo / 发现文档）。
  - `login.245959623.xyz` = website 账号的登录 / 注册入口（`/api/auth/*`）。
  - 本服务**不做 Host 硬分流**：CF 可能把两个域名回源同一实例，靠 URL 路径区分端点，用 Host 头模拟两域名打同一端口已实测均可正常应答。
- **账号真源**（用户原话）：「迁移 website 站点，website 站点包括星集控项目，星集控应当使用 oauth 作为登录授权方式，而账号会被添加星集控的使用权以及相关权利」。
  - 账号库 = website `content/stelarith.db` 的 `users` 表（`node:sqlite` **只读**对接），**不造第二套账号**。
  - 「星集控使用权及相关权利」= 现成 `user_features.flags`，骨架只读透出到 `userinfo.entitlements`；**权利清单 / 写入接口等点单**。
  - 星集控将来以 OAuth 登录 ⇒ 现成客户端 `xingjikong_native` / `xjk_device_public` 即「官方应用」。
- **本轮交付物** = 方案 + 不含 UI 的骨架（验票 / 签发 / 健康检查）。登录页、同意页、注册写库、权利管理 UI 均**不做**，不臆造交互（承 AGENTS.md §9 / m07138「模糊就必须问我」）。

**明确边界（不夸大）**：
- 这不是「网站 OAuth 的迁移完成」，只是**并存的新工程**：website 现役 OAuth 三端点仍在跑，本服务不切流、不改 website 一行代码。
- 真实 `authorize` 需要「已登录用户 + 同意页」，本骨架无 UI，用 login API 签发的会话令牌作「用户已在场且已授权」的**替代凭据**；将来同意页落地只替换会话查找这一段，下游零改动（见 `src/oauth.js` 头注释「骨架接缝」）。
- 迁移期账号库只读 ⇒ 不写 `sessions` 表，令牌改为 **HMAC-SHA256 自签**（`src/tokens.js`），与 website 的随机会话令牌形态不同；未来迁 PG/自建账号库只换 `AccountStore`，上层零改动。

## 二、架构分层（承 admin-server 骨架纪律）

```
src/config.js        Object.freeze(CONFIG) + env 读取器；端口 8861（避 8788/8855/8090/8851-8891）
                     OAUTH_ISSUER / LOGIN_BASE / ACCOUNT_DB（默认推到站点库）/ 各类 TTL
src/account-store.js 账号适配层：node:sqlite 只读 + scrypt 验密 + 歧义 fail-closed
                     + user_features.flags → entitlements
src/clients.js       OAuth 客户端：PUBLIC 哨兵 / timingSafeEqual / 回拨硬失败 / scope 收敛
src/tokens.js        HMAC 自签令牌 + CodeStore（授权码单次使用、先删再判过期、定期 sweep）
src/oauth.js         纯函数协议层：checkAuthorize / exchangeCode / userinfo
src/routes.js        Fastify 路由：health / login / register(501) / session /
                     authorize / token / userinfo / .well-known / clients（SQL 层脱敏）
src/server.js        build() 装配 + 手写 form-urlencoded 解析（不引 @fastify/formbody）
tests/               fixture.mjs（临时库）/ idp.test.mjs（6 组）/ reverse.mjs（7 坏版本）
                     / smoke-live.mjs（真 listen + 双域名 + 生产库只读）
```

依赖：Node >= 22（`node:sqlite` 内置）、fastify ^5.2.0。**无 PG / Redis / PM2 服务**（承用户裁决 `stack_strictness` = 「骨架留接口」），生产部署需 `npm install`；本机 `node_modules` 是指向 `Stelarith-admin-server/node_modules` 的 junction（零下载，已被根 `.gitignore` 排除，不入库）。

## 三、与 website 现役协议的对齐（不造第二套真源）

| 契约 | website 真源 | 本骨架 |
|---|---|---|
| 验密 | `db.ts:583` `scryptSync(pw,salt,64).hex` | 同式复刻（`account-store.js`），`timingSafeEqual` 比对 |
| 账号查找 | `auth.ts:212` 精确 → lower(username) 恰中一条 → lower(email) 恰中一条，命多条 fail-closed | 三连查一致；歧义防线只在**大小写变体**路径生效 |
| 登录态 | `verifyLogin`（`auth.ts:226`）disabled 拒 / pending 放 | 一致 |
| 公开客户端 | `PUBLIC_CLIENT_SECRET='PUBLIC'`，要求**明确不带** secret | 一致（`clients.js`） |
| 回拨校验 | 精确匹配去尾斜杠 / loopback `http://127.0.0.1:<port>/oauth-callback`，不匹配**硬失败** | 一致，绝不回退默认地址 |
| scope | `resolveScope` 收敛到登记范围、空回落 defaultScope | 一致 |
| 授权码 | `issueCode`/`consumeCode` 进程内 Map、单次、5 分钟 | `CodeStore` 同语义 |
| token 返回体 | **同时给 `access_token` 与 `token`（同值）** | 同（桌面端读 `token` 且已装机，改字段名＝逼重装） |
| 凭据传法 | form-urlencoded / JSON / HTTP Basic | 三种全认（`routes.js` `clientSecretOf`） |
| userinfo 字段 | sub/id/username/preferred_username/name/display_name/nickname/email/avatar/picture/role/verified/email_verified/issuer | 同 + `entitlements` + `scope`；头像脏值归空串 |
| 客户端清单 | — | `GET /oauth/clients` **SQL 层脱敏**（SELECT 不含 secret 列）+ map 冗余 `secret:undefined` |

`POST /api/auth/register` 明确返回 **501 NOT_IMPLEMENTED**：迁移期账号库只读、注册归 website，不假装成功（写库路径等点单）。

## 四、CF ingress 改动清单与执行结果（**已于 2026-11-07 推送**）

> 本节原为「只出清单，未改配置」。**2026-11-07 用户批准后已实际推送**，历史清单保留在下方以便追溯。

用户 `oauth_cf` = 「现在授权动 CF ingress」，`cf_token` 裁决为「存进 vault、脚本自读」。CF 是 token 模式 + 远端托管 ingress，改 ingress / 加子域必须走 CF API（本地 config.yml 不生效）。AGENTS.md §4 把 ingress 列为共享触达点「改前先报」——此清单即为报备。

脚本：`scripts/_cf_idp_ingress.py`（**受管 Python**，非 PowerShell；AGENTS.md 铁律「生产动作禁 cmd/PowerShell」）。默认只读干跑，`--apply` 才写。写实常量：AccountId `ed7cc9ac1be3bea41051bb4e56ef1279` / TunnelId `9d95ef14-54c4-4637-894b-0aa91ead6bf6` / Zone `245959623.xyz`（ZoneId `721c72c75357749bcd396bac4be69302`）。

**执行结果（实跑）**：
- 回滚点先落盘：`scripts/_cf_ingress_backup_20261107.json`（推送前完整 `configurations` JSON）。
- `PUT /accounts/{id}/cfd_tunnel/{tid}/configurations` → **200 success=True**；两条 CNAME 建站均 **200**。
- 远端回读（不只看返回值）：6 条 ingress = `www→localhost:8090` / `control→localhost:8788` / `leaderboard→localhost:3000` / **`oauth→127.0.0.1:8861`** / **`login→127.0.0.1:8861`** / catch-all `http_status:404`；`warp-routing` 未被改动。
- 公网验证：`https://oauth.245959623.xyz/health` **200**、`https://login.245959623.xyz/health` **200**；回归 `control.` 与 `www.` 均 **200**。

**两个坑（load-bearing）**：
1. **`origin` 不能写 `localhost`**：IDP 只绑 `127.0.0.1`（IPv4），而 Windows 上 `localhost` 可能解析成 `::1` ⇒ 公网 502。脚本已硬写 `http://127.0.0.1:8861`。
2. **PUT 是整体覆盖**：推送前必须只读核对现有 `config` 顶层键。实测只有 `['ingress','warp-routing']` 且 `warp-routing={"enabled":false}` 与拟写值逐字一致，才确认不会静默丢字段。


## 五、加减归档（全账）

### 新增（13 件，全部在 `Stelarith-idp/`）
| 文件 | 行数 | 作用 |
|---|---|---|
| `package.json` | ~30 | name/type/engines/四脚本 + 三条 why 注释 |
| `src/config.js` | ~75 | 冻结配置 + 默认账号库路径推导 |
| `src/account-store.js` | ~110 | 只读账号适配层 + scrypt + 权利 |
| `src/clients.js` | ~95 | 客户端校验 / 回拨 / scope |
| `src/redirects.js` | ~70 | **统一入口 302 跳转**（选项 2；纯函数，无 I/O） |
| `src/tokens.js` | ~70 | HMAC 令牌 + CodeStore |
| `src/oauth.js` | ~150 | 纯函数协议层 |
| `src/routes.js` | ~185 | 10 个端点 + `onRequest` 跳转钩子 |
| `src/server.js` | ~75 | 装配 + form 解析 |
| `tests/fixture.mjs` | ~95 | 临时库（列对齐生产） |
| `tests/idp.test.mjs` | ~340 | 16 组断言（L1 纯函数 + L2 端到端，含 6 组跳转） |
| `tests/reverse.mjs` | ~215 | 14 坏版本反向验证 |
| `tests/smoke-live.mjs` | ~95 | 真 listen + 双域名 + 生产库只读 |

### 修改
**无**。website / cloud / admin-server / control-qt / 根仓配置**一行未动**（并存新建，承 `backend_relation` 裁决）。

### 删除
**无**。`node_modules` 是本地 junction（不入库），非删除。

### 可恢复性
全部为新增文件，`git rm -r Stelarith-idp/` 即可完整回退；未改任何既有文件，无覆盖风险。

## 六、验证证据（实跑，非推演）

| 层 | 命令 | 结果 |
|---|---|---|
| 语法 | `node --check` 逐文件 | 全过 |
| 主测试 | `node --test tests/idp.test.mjs` | **16/16 PASS**（L1 config/tokens/clients/account-store/oauth/redirects + L2 全链路 + L2 跳转 4 组） |
| 反向验证 | `node tests/reverse.mjs` | **14/14 PASS**（BASE 16/16 全绿 + 13 坏版本全部变红） |
| 真起服务 | `node tests/smoke-live.mjs`（端口 8895） | **9/9 PASS**：真 listen、health 双域名、生产账号库只读可连、双域名路径分流、注册 501、生产库未被写入（users=10）、端口无残留 |
| **公网跳转** | `fetch(..., {redirect:'manual'})` 打真实域名 | `oauth.` 根 → **302** `https://www.245959623.xyz/oauth/authorize`；`login.` 根 → **302** `.../admin/login`；`/health`、`/.well-known` 均 **200 不跳** |
| **公网端到端** | `fetch(..., {redirect:'follow'})` | `oauth.` → 200 / 64366 B（含登录表单）；`login.` → 200 / 24836 B；`/oauth/authorize?client_id=...&state=...` → 200 / 65857 B，**state 原样带到 www** |

反向验证 13 个坏版本（前 7 个是协议层，后 6 个是本轮跳转）：`nosingle`（授权码不删 → 红6）、`noredirect`（回拨不匹配也放行 → 红4）、`noscrypt`（跳过密码比对 → 红4）、`noambiguity`（大小写歧义取第一条 → 红2）、`notokencompat`（去掉 `token` 字段 → 红4）、`noentitlements`（不回权利 → 红4）、`secretleak`（SQL 查出 secret 且不脱敏 → 红2）、`nolanding`（根路径不跳 → 红12）、`nofilter`（不判 Accept 一律跳 → 红4）、`wildpass`（白名单退化成通配 → 红2）、`nohealth`（兜底反向，/health 被跳 → 红4）、`openredirect`（跳转跟随请求 Host → 红12）、`tokenonself`（token_endpoint 指回本站 → 红2）。判据「目标测试出现在 ✖ 列表且仍有 ≥3 个 ✔」，排除语法崩造成的假阳性。

### 四个当场纠正（load-bearing 教训）
1. **反向验证必须改到真正的实现点**：`/oauth/clients` 脱敏真实发生在 **SQL 层**（SELECT 不含 `secret` 列），map 里 `secret:undefined` 只是冗余防线。首版坏版本只改 map 层 ⇒ `r` 里根本没有 secret，断言永远绿（假阴性）。改成「SELECT 全列 + 去 map 脱敏」双行锚点后才变红。与项目里「改 build 副本而非源树」「改 qml 而非 _probe_run」同源。
2. **测试素材必须有鉴别力**：`fixture` 初版造两条**完全相同**用户名 + 错误密码，坏版本「取第一条」仍被密码比对挡住 ⇒ 不红。真实歧义场景是**大小写变体**（站点 `auth.ts:212` 注释明载「注册禁止产生 WuMengAA/wumengaa 并存」），改成 `DupCase`/`dupcase` 双正确密码 + 用 `DUPcase` 查询后，坏版本才变红。
3. **临时目录缺 `node_modules` 会让 BASE 全崩**：`%TEMP%` 向上找不到仓库的 fastify ⇒ `ERR_MODULE_NOT_FOUND`，是假阳性。反向脚本显式建 junction 后修复。另 `CodeStore` 重放断言必须带齐 `client_id`，否则先撞 `invalid_client` 401，测不到「单次使用」。
4. **反向验证自己也会假阴性**：本轮 `nohealth` 首版坏版本写成「删掉 `NEVER_REDIRECT` 循环」，结果**仍全绿** —— 因为 `/health` 与 `/.well-known` 压根不在 `PASSTHROUGH_PREFIX` 白名单里，末尾 `return null` 早把它们拦住了，`NEVER_REDIRECT` 只是**冗余兜底、无独立可测行为**。真实风险是「白名单放开成通配」（`wildpass`）和「兜底反向」（`nohealth` 改为显式返回跳转），改成这两个坏版本后才变红。**教训：写坏版本前先问「删掉/改掉这行，有没有可观测差异」，没有就说明它不是唯一防线，得换一个真能暴露风险的改法。**


## 七、未验证 / 待点单

- **浏览器人工全流程未做**：302 跳转、state 透传、登录、同意、回拨、换令牌这条链只在 `fetch` 层面验到「落到 200 登录页」，**没有真人用浏览器点完一遍**。这是本轮最大的未验证项。
- 登录页 / 同意页 **不自建**（用户裁决选项 2：复用 www 现役页面）。因此本服务的 `POST /api/auth/login`、`/api/auth/register`(501)、`/oauth/authorize`(骨架 401) 均为**并存备用**能力，不是主路径 —— 主路径是 302 到 www。
- 未与 website 现役 OAuth 做真实并联 / 切流对照；`userinfo.entitlements` 的权利清单为空表（`user_features` 当前无数据行）。
- HMAC 自签令牌与 website 随机会话令牌形态不同；星集控桌面端若将来切到本 IDP，需确认它读 `token` 字段且接受自签令牌验签方式（当前桌面端仍连 website）。
- `node:sqlite` 为 Node 实验特性（有 ExperimentalWarning），生产锁 Node 22+ 且需评估升级风险。
- **IDP 重启自启未实测**：`schtasks` 的双触发器（`BootTrigger` + 每 5 分钟 `TimeTrigger`）与 `ExecutionTimeLimit=PT0S` 已按 skill 写好，但**没有真重启机器验证**；崩溃自愈的刻度恢复（等 5 分钟看它自己起来）也未验。
- 双钟时间轴 / 会话 UA 突变检测等 website 既有安全细节未在本骨架复刻（骨架范围外）。
- **issuer 口径与页面落点不完全一致**（已知、刻意保留）：`issuer` 与 `authorization_endpoint` 是 `https://oauth.245959623.xyz`（声明的那台会回答 `/.well-known`），但浏览器 302 之后实际页面在 `www.`。`token_endpoint`/`userinfo_endpoint` 已指向 `www.` —— 因为授权码由**站点**的进程内 CodeStore 签发，本站换不了（指本站 = `invalid_grant`）。这是「选项 2」的必然结果，不是配置遗漏。

