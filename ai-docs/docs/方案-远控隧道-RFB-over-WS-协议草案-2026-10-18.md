# 协议草案 · 远控隧道（RFB over WS）· 2026-10-18

> 目的：让老师端跨网连到教室机本机的 VNC(5900)，**不依赖 WebRTC/ICE**。
> 状态：P1 实现依据（本文件先定协议，再写代码）。

---

## 1. 目标 / 非目标

**目标**
- 教室机在 NAT 后（无公网 IP）也能被老师端连上：由 agent **主动外拨**到云端。
- 云端只做**字节中继**，不解析 RFB，不认识帧语义。
- 一条隧道 = 一条 TCP 会话，语义上与"老师端直连 5900"等价。

**非目标（明确不做）**
- 不做通用 TCP 代理：**目标地址由 agent 写死**（`127.0.0.1:5900`），云端不能指定任意 host/port。
- 不做多路复用：一条隧道一条连接，够用且简单。
- 不做 UDP（VNC 不需要）。

---

## 2. 端点与握手

```
老师端 ──WS /ws/tunnel────────► 云端 ◄────WS /ws/tunnel-agent── agent 的第二个连接
                                          ▲
                                          └─ 指令走 agent 主连接（已鉴权的 /ws/agent）
```

| 方向 | 端点 | 鉴权方式 |
|---|---|---|
| viewer → cloud | `wss://host/ws/tunnel` | `{type:'auth', payload:{token}}`（复用 viewer 长期令牌/票据） |
| agent → cloud | `wss://host/ws/tunnel-agent` | 一次性 `sid` + `key`（cloud 通过**已鉴权的 agent 主连接**下发，不重复实现设备鉴权） |

---

## 3. 消息表（文本帧，均为 v1 信封 `{v:1,type,id,ts,payload}`）

| # | 方向 | type | payload | 说明 |
|---|---|---|---|---|
| 1 | viewer→cloud | `auth` | `{token}` | 沿用现有 viewer 鉴权；失败回 `error` 并断开 |
| 2 | cloud→viewer | `tunnel.ready` | `{}` | 鉴权通过 |
| 3 | viewer→cloud | `tunnel.open` | `{uid}` | 请求连某台设备 |
| 4 | cloud→agent(主连接) | `tunnel.open` | `{sid, key, port:5900}` | `key` 是 16 字节随机（hex），只下发一次 |
| 5 | agent→cloud | `tunnel.attach` | `{sid, key}` | 在 `/ws/tunnel-agent` 上发出 |
| 6 | cloud→agent | `tunnel.attached` | `{sid}` | 配对成功，之后可发二进制 |
| 7 | cloud→viewer | `tunnel.opened` | `{sid, uid}` | 对端就绪 |
| 8 | 双向 | **二进制帧** | 原样字节 | RFB 流，不解释、不加头 |
| 9 | 任一方 | `tunnel.close` | `{reason}` | 通知对方并关闭 |

**时序**：viewer 的 `tunnel.open` 到达 → cloud 校验权限 → 下发 4 → agent 拨 TCP 并发出 5 →
cloud 配对 → 回 6/7 → 双方开始转发二进制。任何一步失败 → 回 `error`/`tunnel.close`。

---

## 4. 字节流与背压

- 二进制帧**每条 = 一段原始字节**（TCP 读到的块），不做分片重组、不加头。
- 单向积压超过 **4 MB** 就暂停对侧读取（TCP `pause()` / socket `pause()`），
  降到 1 MB 以下再恢复；否则全屏 14 MB 的 Raw 帧会把内存打爆。
- WS `maxPayload` 提到 8 MB（Raw 全帧 14 MB 会被 TCP 分多次读，单条不会那么大，但留余量）。

---

## 5. 权限与安全

| 项 | 规则 |
|---|---|
| 谁能开隧道 | viewer 令牌/票据通过 **且** `canAccess(ident, 设备班级)` 通过（与"看画面"同一口径） |
| 设备状态 | 必须在线；不在线回 `DEVICE_OFFLINE` |
| 并发 | 每台设备最多 **1 条**隧道；新的 open 会把旧的踢掉（旧的一侧收 `tunnel.close{reason:'superseded'}`） |
| 目标 | agent 只连 `127.0.0.1:5900`，云端不下发 host |
| 时长 | 单会话上限 **2 小时**、空闲 **30 分钟**（无字节）自动断 |
| 审计 | 开/关各写一条事件（含 uid、viewer 身份、时长、字节数），**不写逐帧** |

---

## 6. 失败码

`NOT_AUTHED` / `NO_PERMISSION` / `DEVICE_OFFLINE` / `BAD_SID` / `TUNNEL_BUSY` /
`AGENT_DIAL_FAILED`（agent 连不上 5900，通常是 VNC 服务没起来）/ `TIMEOUT`

---

## 7. 验收判据（P1 做完要能给出这些）

1. 用真实 UltraVNC + 我们的 RFB 探针，**经云端隧道**认证成功并抓出一帧（不直连 5900）。
2. 非授权 uid（不在 `canAccess` 范围）开隧道被拒，事件里留痕。
3. 设备离线时 viewer 收到 `DEVICE_OFFLINE`，不会挂住。
4. 断开 viewer → agent 侧 TCP 关闭、agent 不残留连接；重开能恢复。
5. 连续 60 秒拉帧，云端进程内存无持续增长（背压生效）。

---

## 8. P1 实现结果（2026-10-18 03:15–03:35，已提交 `52573ae`）

### 8.1 代码

| 文件 | 作用 |
|---|---|
| `Stelarith-cloud-ws/src/tunnel.js`（新增，约 250 行） | 两条 WS 端点、会话表、字节中继、背压、巡检、审计事件 |
| `Stelarith-cloud-ws/src/index.js` | 升级分支加 `/ws/tunnel` 与 `/ws/tunnel-agent`；创建 tunnel 实例 |
| `Stelarith-cloud-ws/src/registry.js` | 新增 `sendToAgentMsg(uid,type,payload)`（tunnel.open 走它） |

### 8.2 验证（隔离实例 8095 + 假 agent/假 viewer，后端接真实 UltraVNC 1.8.3.0）

```
[viewer] 鉴权: tunnel.ready
[viewer] 隧道贯通 {'sid': '5772e7b533211af7b0', 'uid': 'PROBE-TUNNEL'} 用时 2 ms
[viewer] 服务器版本: RFB 003.008
[viewer] 安全类型: [17, 117, 2]
[viewer] 认证: OK
[viewer] 桌面 2560x1440 bpp=32 名称=n7-20091211 ( 192.168.1.248 ) - service mode
[viewer] 经隧道取到整帧: 14.06 MB, 267 ms (52.7 MB/s)
PASS 隧道 → RFB 全链路通过
```

事件账目（`远控隧道关闭` 一行直接给出流量）：

```
{"msg":"远控隧道关闭","uid":"PROBE-TUNNEL","sid":"5772e7b5…","reason":"probe done",
 "seconds":1,"upKiB":0,"downKiB":14400}
```

失败分支：

```
tunnel.open{uid:"NO-SUCH-DEVICE"} → error{code:"DEVICE_OFFLINE"}
```

### 8.3 与 P1 验收判据对照

| 判据 | 结果 |
|---|---|
| ① 经云端隧道认证并抓帧 | ✅ 认证 OK、14.06 MB 整帧 |
| ② 非授权 uid 被拒 | ⏳ 静态 viewer 令牌是全权限，`NO_PERMISSION` 分支未实测（代码路径在，等有班级身份的票据再测） |
| ③ 设备离线 → `DEVICE_OFFLINE` | ✅ |
| ④ 断开 viewer → agent 侧连接关闭、可重开 | ✅ 关隧道后 agent 侧 TCP 随之关闭；重开新 sid 正常（连续两次都通） |
| ⑤ 60 秒拉帧内存不增长 | ⏳ 未做长时间压测（背压逻辑已实现，未验证） |

### 8.4 踩到的坑（给后来人）

- **同 uid 重连会踢掉旧连接**（云端既有规则）。压测/调试时如果起了多个探针实例，
  新实例会把旧实例踢下线，日志表现为"莫名其妙 Connection to remote host was lost"。
- RFB 的 `FramebufferUpdate` 是 **type(1) + padding(1) + nrects(2)**，
  漏读 padding 会让后续解析整体错位（我第一版探针就写成 0 字节，看起来"通了但没画面"）。
- Python 探针重定向到文件时要 `-u`，否则日志一片空白，容易误判成"没跑起来"。
