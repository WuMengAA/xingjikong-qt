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

## 四、CF ingress 改动清单（**只出清单，未改配置**）

用户 `oauth_cf` = 「现在授权动 CF ingress」，但 `cf_token` 裁决为「存进 vault、脚本自读」，而 **vault 当前仅 `github-pat` 一条，`CF_API_TOKEN` 未到位**；且 CF 是 token 模式 + 远端托管 ingress，改 ingress / 加子域必须走 CF API（本地 config.yml 不生效）。AGENTS.md §4 把 ingress 列为共享触达点「改前先报」——此清单即为报备。

脚本：`Stelarith-xingjikong-qt/scripts/add-cloud-ingress.ps1`（幂等，支持 `-WhatIfOnly` 干跑）。写实常量：AccountId `ed7cc9ac1be3bea41051bb4e56ef1279` / TunnelId `9d95ef14-54c4-4637-894b-0aa91ead6bf6` / Zone `245959623.xyz`。

要做的两件事（**token 到位后才执行**）：
1. 新增两条 hostname 路由，`origin` 指向本机 `127.0.0.1:8861`（或生产部署后的实际端口）：
   - `oauth.245959623.xyz` → 8861
   - `login.245959623.xyz` → 8861
   - **顺序敏感**：脚本注释明载「ingress 从上往下先命中先生效，新路由必须插在第一条通配规则之前」，否则被通配规则静默吞掉。
2. 自动建两条 CNAME → `<TunnelId>.cfargotunnel.com`（proxied）；若 DNS 已由别的系统托管可用 `-SkipDns`。

前置条件（缺一不可，如实登记）：
- 用户把 `CF_API_TOKEN` 存进 vault（`vault_set`），脚本内部解密调用、明文不进对话；权限需 Account>Cloudflare Tunnel>Edit + Zone>DNS>Edit。
- 生产环境先确定 IDP 的实际监听 / 部署方式（当前骨架默认 `127.0.0.1:8861`，仅本机）。
- 本机 `C:\Users\Administrator\.cloudflared\` 为空（无 config.yml / cert.pem），再次印证必须走 CF API。

**当前状态**：未新增 DNS、未改 ingress、未重启 / 未触碰任何生产进程（承铁律 4）。公网 `control.245959623.xyz` 从本机 curl 曾超时（HTTP 000），本次未复测、不下结论。

## 五、加减归档（全账）

### 新增（12 件，全部在 `Stelarith-idp/`）
| 文件 | 行数 | 作用 |
|---|---|---|
| `package.json` | ~30 | name/type/engines/四脚本 + 三条 why 注释 |
| `src/config.js` | ~75 | 冻结配置 + 默认账号库路径推导 |
| `src/account-store.js` | ~110 | 只读账号适配层 + scrypt + 权利 |
| `src/clients.js` | ~95 | 客户端校验 / 回拨 / scope |
| `src/tokens.js` | ~70 | HMAC 令牌 + CodeStore |
| `src/oauth.js` | ~150 | 纯函数协议层 |
| `src/routes.js` | ~165 | 9 个端点（health / login / register / session / authorize / token / userinfo / .well-known / clients） |
| `src/server.js` | ~75 | 装配 + form 解析 |
| `tests/fixture.mjs` | ~95 | 临时库（列对齐生产） |
| `tests/idp.test.mjs` | ~330 | 6 组断言（L1 五组 + L2 全链路） |
| `tests/reverse.mjs` | ~170 | 7 坏版本反向验证 |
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
| 主测试 | `node --test tests/idp.test.mjs` | **6/6 PASS**（L1 config/tokens/clients/account-store/oauth + L2 全链路） |
| 反向验证 | `node tests/reverse.mjs` | **8/8 PASS**（BASE 6/6 全绿 + 7 坏版本全部变红） |
| 真起服务 | `node tests/smoke-live.mjs`（端口 8895） | **9/9 PASS**：真 listen、health 双域名、生产账号库只读可连、双域名路径分流、注册 501、生产库未被写入（users=10）、端口无残留 |

反向验证 7 个坏版本：`nosingle`（授权码不删 → 红6）、`noredirect`（回拨不匹配也放行 → 红4）、`noscrypt`（跳过密码比对 → 红4）、`noambiguity`（大小写歧义取第一条 → 红2）、`notokencompat`（去掉 `token` 字段 → 红4）、`noentitlements`（不回权利 → 红4）、`secretleak`（SQL 查出 secret 且不脱敏 → 红2）。判据「目标测试出现在 ✖ 列表且仍有 ≥3 个 ✔」，排除语法崩造成的假阳性。

### 三个当场纠正（load-bearing 教训）
1. **反向验证必须改到真正的实现点**：`/oauth/clients` 脱敏真实发生在 **SQL 层**（SELECT 不含 `secret` 列），map 里 `secret:undefined` 只是冗余防线。首版坏版本只改 map 层 ⇒ `r` 里根本没有 secret，断言永远绿（假阴性）。改成「SELECT 全列 + 去 map 脱敏」双行锚点后才变红。与项目里「改 build 副本而非源树」「改 qml 而非 _probe_run」同源。
2. **测试素材必须有鉴别力**：`fixture` 初版造两条**完全相同**用户名 + 错误密码，坏版本「取第一条」仍被密码比对挡住 ⇒ 不红。真实歧义场景是**大小写变体**（站点 `auth.ts:212` 注释明载「注册禁止产生 WuMengAA/wumengaa 并存」），改成 `DupCase`/`dupcase` 双正确密码 + 用 `DUPcase` 查询后，坏版本才变红。
3. **临时目录缺 `node_modules` 会让 BASE 全崩**：`%TEMP%` 向上找不到仓库的 fastify ⇒ `ERR_MODULE_NOT_FOUND`，是假阳性。反向脚本显式建 junction 后修复。另 `CodeStore` 重放断言必须带齐 `client_id`，否则先撞 `invalid_client` 401，测不到「单次使用」。

## 七、未验证 / 待点单

- 未接公网、未改 CF ingress（等 `CF_API_TOKEN` 入 vault + 生产部署形态确认）。
- 登录页 / 同意页 / 注册写库 / 权利管理 UI **未做**（用户裁决等点单）。
- 未与 website 现役 OAuth 做真实并联 / 切流对照；`userinfo.entitlements` 的权利清单为空表（`user_features` 当前无数据行）。
- HMAC 自签令牌与 website 随机会话令牌形态不同；星集控桌面端若将来切到本 IDP，需确认它读 `token` 字段且接受自签令牌验签方式（当前桌面端仍连 website）。
- `node:sqlite` 为 Node 实验特性（有 ExperimentalWarning），生产锁 Node 22+ 且需评估升级风险。
- 双钟时间轴 / 会话 UA 突变检测等 website 既有安全细节未在本骨架复刻（骨架范围外）。
