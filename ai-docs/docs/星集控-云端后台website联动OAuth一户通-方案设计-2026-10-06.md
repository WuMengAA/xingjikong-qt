# 星集控 · 云端后台与 website 联动 + 账户 OAuth 一户通（方案设计）

> 日期：2026-10-06　状态：**调查完成，未改任何代码**（本轮零改动，只有这一份设计）
> 涉及两个仓库：`Stelarith-cloud-ws`（云端 + 自带 `src/admin.html` 单页后台）、
> `Stelarith-website/stelarith`（站点，SvelteKit，仓库 origin `WuMengAA/CIMS-Next`）

---

## 0. 一句话结论

站点**已经是一个完整的 OAuth2 授权服务器**（`/oauth/authorize|token|userinfo`，DB 表 `oauth_clients`
登记多客户端），云端**已经与站点共用一把 HMAC 密钥并支持站点签发的短票**（WS 通道在用）。
所以「一户通」不需要新造协议：**把现成的站点 OAuth 引导到云后台登录页，再用已有的 HMAC 密钥
签发一张「云端管理会话票」给浏览器**，云后台就再也不用手输 `CLOUD_VIEWER_TOKEN`，
而且能知道「是哪个站点用户在操作」——这才是一户通真正要的东西（现在是「持令牌者=全量 admin」）。

不推荐的做法：让浏览器直接拿网站会话令牌当 Bearer（云端验不了，要共享站点 SESSION_SECRET，脏）；
也不推荐一上来就把云后台整个搬到站点后面（反向代理，风险大，见 §5-B）。

---

## 1. 现状事实（本轮逐条读代码核对，含行号）

### 1.1 云端后台（`Stelarith-cloud-ws`）

| 事实 | 位置 |
|---|---|
| 后台是单页 `admin.html`（911 行），由云端 `GET /admin` 同源返回 | `src/index.js:338-343` |
| 令牌存 `localStorage['admin_token']`，`api()` 每次带 `Authorization: Bearer <token>` | `src/admin.html:440,476-486` |
| 登录 = 手输 `CLOUD_VIEWER_TOKEN`（浏览器粘贴长令牌）；换令牌走 `POST /api/admin/config` 写 .env 再重启 | `src/admin.html:446-466`；`src/index.js:357-380` |
| **HTTP 管理面只认静态长令牌**：`isManageApi` 集合里任意路径，`token !== VIEWER_TOKEN` → 401 fail-closed | `src/index.js:257-271` |
| **HTTP 面没有票据通道、没有 uid/角色**，谁持令牌谁就是全量 admin（含 `/api/frame` 看教室机画面） | 同上 |
| WS `/ws/viewer` **已支持双通道**：`token`（uid=null）或站点签发的短票 `verifyViewerTicket`（返回 uid） | `src/index.js:578-587` |
| 云端自己也会签票（`mintViewerTicket`），格式只有一处定义，方便自测 | `src/ticket.js:26-33` |
| 云端**零 OAuth 相关代码**（全目录 grep `oauth` 无命中） | 已查 |
| 云端密钥三件套：`CLOUD_WS_TOKEN` / `CLOUD_VIEWER_TOKEN` / `CLOUD_VIEWER_SECRET` | `cloud-ws/.env` |

### 1.2 站点（`Stelarith-website/stelarith`）

| 事实 | 位置 |
|---|---|
| **已是 IdP**：授权页（内联登录 + 同意页、多客户端、已登录直接出同意页） | `src/routes/oauth/authorize/+page.server.ts` |
| token 端点（authorization_code，code 5 分钟单次；返回**网站会话令牌**，同时给 `access_token`/`token` 两键兼容桌面端） | `src/routes/oauth/token/+server.ts` |
| 客户端注册表（DB 表 `oauth_clients` 为运行时真源 + `content/oauth-clients.json` 作种子，按 mtime 热加载） | `src/lib/server/oauth-clients.ts:73-140` |
| 已登记客户端：`xingjikong_native`（桌面端，loopback）、`voicehub`（标准 Web 回拨） | `content/oauth-clients.json` |
| 会话 = `admin_token` cookie（httpOnly + SameSite=Strict + `COOKIE_SECURE=true`），`verifyToken/makeToken` | `src/lib/server/auth.ts:569,652`；`session.ts:24-32` |
| 权限 = `userCan(user, action)`，Action 含 `viewConsole / sendBroadcast / manageOAuth …`；`/admin/console` 走 viewConsole 门槛 | `src/lib/permissions.ts`；`src/hooks.server.ts:46-64` |
| **现成的「站点代签短票 → 浏览器连云端」范式**（mobile 管理页在用） | `src/routes/admin/console/mobile/ticket/+server.ts` + `mobile/+page.svelte:115-147` |
| 站点 → 云端 的已知唯一合法通道：服务端 `broadcast.ts` 带 Bearer（`viewConsole` 权限 + 签票共用 `CLOUD_VIEWER_SECRET`） | `broadcast.ts`；`cloud-ticket.ts` |
| 站点已配三键：`PUBLIC_CLOUD_WS_URL` / `CLOUD_VIEWER_SECRET` / `CLOUD_VIEWER_TOKEN` | `website/.env:125-127` |
| 控制台里**没有**任何「打开云端后台」入口（全站 grep 8788 无命中） | 已查 |

### 1.3 两端已有的可复用件（一户通不新造轮子）

1. OAuth2 授权码流程（含同意页、code 防重放、client 白名单 + 回拨白名单）
2. HMAC-SHA256 票据格式 `v1.<exp>.<uidB64>.<nonce>.<sig>`，TTL 2 分钟，站点/云端同实现
3. `userCan(role, action)` 权限模型与 `viewConsole` 门槛
4. 浏览器端「取票 → 用票连云端」的现成代码（mobile 页），可照抄到 `admin.html`

---

## 2. 四个硬约束（决定了方案长相）

1. **跨域/混合内容**：云后台在 `http://<云>:8788`，站点在 `https://www.245959623.xyz`。
   浏览器从 https 页面顶层导航到 http 是被允许的（只是地址栏不安全），但**跨域 fetch 要 CORS**。
   → 方案里所有「拿票」的动作都设计成**顶层导航 + URL hash 回传**，全程零 CORS 改动
   （hash 不会发到服务端，不进访问日志）。
2. **浏览器不能长期持令牌**（`admin.html` 现在的 `localStorage` 长期令牌 = F12 一抄即永久泄露）。
   → 新票默认 TTL 8 小时且可续、可吊销；且**长期令牌通道必须保留**（见 §3.4 回滚要求）。
3. **站点 `broadcast.ts` 是云端 HTTP 面的既存调用方**（它带 Bearer 静态令牌）。
   任何「只认新通道」的实现都会**当场打断站点广播** → 必须双通道并行，且这条路线不能在 P0 里摘。
4. **生产不停机**：8788 上跑的就是生产云端，`admin.html` 与 `broadcast.ts` 都在用。
   改完必须能原地回退：旧版 `admin.html`（手输令牌）继续可用。

---

## 3. 「一户通」的三层，以及我建议的范围

| 层 | 含义 | 建议 |
|---|---|---|
| **L1 登录一户通** | 云后台不再手输 `CLOUD_VIEWER_TOKEN`，用站点账号登录（OAuth 授权码 + 同意页） | ✅ 一期必做 |
| **L2 会话一户通** | 后台开着期间站点会话还在就一直有效（自动续票，不反复登录） | ✅ 一期必做 |
| **L3 权限一户通** | 云后台每个操作按站点角色/称号鉴权（现在持令牌=全量 admin） | ⚠️ 分两步：P0 只 gate `viewConsole`（能开后台），P1 再逐动作收敛 |

理由：L3 全量收敛要把站点 `ROLE_DEVICE_ACTIONS / broadcastScope / CLASS_BIND_LIMITS` 传给云端并在云端实现，
跨工程、跨进程、还要跟「桌面 viewer 也用同一条 WS」互相干扰；而教室场景里能开云后台的人本就该是少数
（站点侧 `viewConsole` 已经是 L4 门槛），先做「能开后台」这一道闸，收益最大、风险最小。

### 3.1 推荐的登录时序（路线 A）

```
[浏览器 · 云后台 http://<云>:8788/admin]
  点击「用站点账号登录」
        │ 顶层导航（无 CORS）
        ▼
[站点 https://www.245959623.xyz/oauth/authorize?client_id=cloud_admin
        &redirect_uri=https://www.245959623.xyz/admin/console/cloud/link
        &response_type=code&state=<云后台随机state>&scope=console]
  未登录 → 内联登录(verifyLogin) → 已登录 → 同意页
        │ code（5 分钟，单次）
        ▼
[站点 /admin/console/cloud/link（服务端页面）]
  ├─ 用 code + client_secret 服务端 POST /oauth/token  → 网站会话令牌（30d）
  ├─ 服务端拿该令牌（cookie: admin_token=…）请求 /api/console/cloud/session
  │     → 站点校验 verifyToken + userCan(u,'viewConsole')
  └─ 302 → http://<云>/admin#t=<v2票>&u=<用户名>&state=<state>
        │  （hash 不进服务端日志，同源导航无 CORS）
        ▼
[云后台 admin.html] DOMContentLoaded 读 location.hash
        ├─ 校验 state（与 sessionStorage 里的比）→ 校验票签名/有效期（同 CLOUD_VIEWER_SECRET）
        ├─ 存 sessionStorage.cloud_ticket + 用户/角色展示
        └─ history.replaceState(null,'','/admin') 清掉 hash
        │
        ├─ 之后：所有 /api/* 用 Bearer <v2 会话票>
        └─ 续票：页面每 30 分钟（或 visibilitychange 转可见时）访问站点
                 /admin/console/cloud/session（服务端，站点的 admin_token cookie 仍有效）
                 → 换一张新 v2 票；失败（站点已登出/权限被收）→ 退回登录页
```

### 3.2 票据格式（新增 `v2`，复用同一把密钥）

```
v2.<expMs>.<uidB64>.<roleB64>.<nonce>.<sig>
签名内容 = "v2.<expMs>.<uid>.<role>.<nonce>"，HMAC-SHA256(CLOUD_VIEWER_SECRET)
```

- TTL 默认 8 小时（可配 `CLOUD_SESSION_TTL_MS`），比 mobile 的 2 分钟长——因为后台要连续用；
  同时**仍然短于**现在「永久有效」的长期令牌，净收益。
- `roleB64` 放站点称号（如 `techrep` / `admin`），云端只用来判 `viewConsole`，P1 再逐动作。
- 签发方**永远是站点服务端**（云节点不自己签，否则绕过 `userCan`）。

### 3.3 端点变更预览（本轮**未实施**，等点单）

**站点新增**
- `content/oauth-clients.json` 增一条 `cloud_admin`：`redirectUris:["https://www.245959623.xyz/admin/console/cloud/link"]`、`scopes:["console"]`、密钥读 `CLIENT_CLOUD_ADMIN_SECRET`
- 新端点 `src/routes/api/console/cloud/session/+server.ts`：吃 `cookie: admin_token=<网站令牌>`（沿用 `sessionUser`），验 `userCan(u,'viewConsole')`，签 v2 票返回
- 新页面 `src/routes/admin/console/cloud/link/+page.server.ts`：收 code → 服务端换网站令牌 → 调上面的 session 端点 → 302 回云后台并带 hash
- `.env` 增 `CLIENT_CLOUD_ADMIN_SECRET`

**云端新增/修改**
- `src/ticket.js` 增 `mintCloudSession` / `verifyCloudSession`（`v2` 格式，与站点双写，注释互指）
- `src/index.js`：`isManageApi` 分支改为 **双通道**——`token === VIEWER_TOKEN` **或** `verifyCloudSession()` 通过；通过时把 `uid/role` 带进 `pushEvent` 审计（现在 only 报「鉴权失败」）
- `src/admin.html`：登录页加「用站点账号登录」按钮 + hash 收票 + 续票定时器 + 顶栏显示当前站点账号与「用站点账号登录/退出」

**既有行为差异（要写清楚，别当成小事）**

| 项 | 现在 | 改后 |
|---|---|---|
| 浏览器持有的东西 | 长期 `CLOUD_VIEWER_TOKEN`（永久） | 8h 可续会话票（可吊销） |
| HTTP 面 401 语义 | 只有「令牌不对」 | 「令牌不对」/「票过期/签名不对」/「无 viewConsole」三种， message 要区分（fail-closed 不变） |
| 审计 | 只报失败 | 失败 + 成功都带 uid/role |
| 站点 broadcast | 用长令牌（P0 **不动**） | 同（P0 不摘） |
| 桌面 viewer WS | token/ticket 双通道 | **完全不动** |

### 3.4 兼容与回滚（铁律）

1. `token !== VIEWER_TOKEN` 这一路**必须保留**，P0/P1 都不许删——`broadcast.ts` 在用它，删了站点广播当场断。
2. WS 双通道**完全不动**（桌面端 in-flight，一动就出事）。
3. 回滚 = 把 `admin.html` 换回旧版（手输令牌照旧能进），云端改一行 `CLOUD_ADMIN_TICKET=off` 即可关掉新通道。
4. 旧令牌 `CLOUD_VIEWER_TOKEN` 留着不放开权限，只是「备用口令」。

---

## 4. 备选路线（为什么不选）

- **B · 站点反向代理云后台**（`https://site/cloud/*` → `http://127.0.0.1:8788`）：同源后 cookie 直接继承，一户通最彻底。
  但要把 `/ws/viewer`（WS 升级）和 `/api/frame`（JPEG 二进制）一起代理，SvelteKit hooks 里做流转发坑多，
  还要改 CSRF/origin 语义、把 8788 整个搬到站点后面（生产链路大改）。**列为 P2 可选**，一期不做。
- **C · 只在控制台加个「打开云后台」按钮**：本质是 A 的入口，单独做没意义（A 做完后顺手加一个即可，P1）。
- **不做的**：让云端直接验网站会话令牌（要共享站点 SESSION_SECRET，一把钥匙开两把锁）；
  用 implicit/密码模式（拖浏览器端的 client_secret）；给 admin.html 传长期令牌（现状问题本身）。

---

## 5. 分期

| 期 | 内容 | 体感 |
|---|---|---|
| **P0** | 站点登记 `cloud_admin` 客户端 + session 端点 + link 页；云端 `v2` 票据（`ticket.js` + `isManageApi` 双通道 + 审计带 uid）；`admin.html` 新登录按钮 + hash 收票 + 续票 | 云后台能「用站点账号登录」，手输令牌仍可用 |
| **P1** | L3 第一步：云端从票读角色，只 gate `viewConsole`（无权限者 401 + 明确文案）；控制台加「打开云端后台」入口；审计展示 uid | 权限真正一户通（至少「谁能进后台」） |
| **P1+** | L3 第二步：逐动作权限（`sendBroadcast` / 设备动作按 `ROLE_DEVICE_ACTIONS`） | 细粒度 |
| **P2** | 路线 B（反向代理，同源化）；订阅/撤销会话票（站点登出时让云端提前失效）；回收长期令牌（**须你点单**） | 收尾 |

## 6. 验证计划（P0 前必跑）

起一份备用端口云端实例（18999，与生产 8788 隔离）+ 站点本地实例，脚本断言：

1. 长令牌仍 200、`/api/devices` 可读；错误令牌 401（**回归**，防手输通道被打断）
2. 站点未登录 → 取 v2 票 401；已登录但**无** `viewConsole` → 401 且 message 明确
3. 已登录且有 `viewConsole` → 200，票可验，uid/role 正确
4. 篡改票（改一个字符）/ 过期票（TTL 调到 1s 再造）/ 用别的密钥签的票 → 401，分别报不同 reason
5. OAuth 全链路：authorize → code → `/oauth/token`（服务端）→ session 端点 → 302 到 `http://<云>/admin#t=…`（用 curl + `-i` 看 Location，不落日志）
6. hash 收票后 `location.hash === ''`（replaceState 生效），票进 sessionStorage
7. 续票：手动把票 exp 改近（或 TTL=10s）→ 定时器换到新票，旧票再请求 401
8. 审计事件里有 uid/role；审计日志脱敏（不打印票本身）
9. 旧版 `admin.html`（git 里那份）仍能手输令牌进后台（回滚演练）

## 7. 风险

| 风险 | 处置 |
|---|---|
| 8788 是 http，OAuth 回拨后浏览器标「不安全」 | 文档写明；真要清白就 P2 把 8788 挂 `cloud.245959623.xyz` 上 TLS（顺带解决 §2-1） |
| 站点 `/oauth/authorize` 的 `inspect()` 四道闸（客户端登记/未停用/回拨登记/密钥已配）任一不满足会在**同意前**就失败 | P0 先把 4 项在同一次验证里全过（照 mobile/ticket 的 fail-closed 写法），失败给中文原因 |
| hash 里的票可能被浏览器历史/书签留存 | `replaceState` 清掉；且票 8h 过期；不做「把票写进 URL path」 |
| 站点会话到期但云后台还开着 | 续票失败 → 明确退回登录页并提示「站点会话已过期」，不静默 401 刷屏 |
| 生产云端正在跑，改 `admin.html` 要重启才生效 | 与上次 OTA/后台对齐一样：**生产重启**另排窗口，本地先起 18999 验证 |

## 8. 本轮声明

- **本轮零代码改动**（只做了读代码 + 写这一份方案），零提交、零推送（且远端 `cloud`/`workspace` 两个分支因 PAT 失效仍未推送，本地提交 `e88c0b5`/`919380e` 还在）。
- **没验证的部分**：OAuth 全链路、票签发/验签、admin.html 新登录页**一行都没跑过**，连开发实例都没起；
  站点未构建（`build/index.js` 仍是旧文案）、生产云端未重启（32 动作下拉与 OTA 新护栏未生效）。
- **等你在下面三件事上点单**（范围/路线/是否开工）之后再动手。
