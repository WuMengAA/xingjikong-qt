# 通知 API v1 · 冻结契约

> 状态：**FROZEN** ｜ 版本：**v1.0** ｜ 冻结日期：**2026-11-29**
> 适用范围：云端 HTTP 下发入口、被控端 `notify` 执行、回执对账、插件/自动化/课表等内部触发入口。
> 本文是通知协议的**规范面**；开发者 Wiki 是阅读面，二者冲突以本文 + 生产代码为准。

## 0. 一句话

调用方只提交 `uid + action=notify + params`；云端只保证「写进在线连接」，
展示与否由被控端按固定门控链决定；要确认结果必须用 `notice_id` 查回执，不能把 `sent` 当 `shown`。

## 1. 端点

### 1.1 下发

```http
POST /api/instructions
Authorization: Bearer <CLOUD_VIEWER_TOKEN | 网站账号签发的管理台票据>
Content-Type: application/json
```

请求体顶层**只允许**三个字段：

```json
{ "uid": "class_xlzx_2028_08", "action": "notify", "params": { "title": "..." } }
```

- `uid`：必填，目标设备唯一 id。
- `action`：必填，通知固定为 `notify`。
- `params`：必填，对象；缺省按 `{}` 处理，但 `title` 为空会被设备拒。

成功：

```json
{ "ok": true, "state": "sent", "uid": "class_xlzx_2028_08", "action": "notify" }
```

`state=sent` 的语义是**已写入该设备的在线连接**，不是已展示、不是已读。

### 1.2 回执查询

```http
GET /api/instructions/notice?notice_id=20261129001
Authorization: Bearer <同上>
```

- `notice_id` 必须是**正整数**（十进制）。云端按 `Number()` 解析；非数字返回 400。
- 响应：

```json
{ "ok": true, "noticeId": 20261129001, "receipts": [
  { "uid": "class_xlzx_2028_08", "state": "done", "result": "done" }
] }
```

`receipts` 按 `uid` 去重，保留该 `notice_id` 下最新一条回执。

## 2. 鉴权与权限

- 缺失、无效、过期令牌 → `401 AU1003 / TOKEN_INVALID`。
- 令牌有效但目标设备不在其 `scopes` 内 → `403 PV4002 / NO_DEVICE_PERMISSION`。
- 下发前必须过 `canReach(identity, deviceClassCode)`；REST 入口与 WS 管理入口同一口径。
- 不允许用设备令牌调用本端点；设备令牌只用于设备侧注册/回执/上传。

## 3. `params` 字段

| 字段 | 类型 | 必填 | 语义 |
|---|---|---|---|
| `title` | string | **是** | 标题；空串/纯空白 → 设备回执 `failed`，error `notify 缺 title` |
| `content` | string | 否 | 正文；空则用标题 |
| `kind` | string | 否 | 展示形态，见 §4；空/未知 → `popup`（Centered） |
| `seconds` | int | 否 | 展示秒数，`0..3600`；`0`/缺省按字数自适应，约 5 秒起 |
| `notice_id` | int | 否 | 对账键；必须正整数，用于 `GET /api/instructions/notice` |
| `id` | string | 否 | 业务幂等键；循环提醒用 `notice_id` 优先，其次 `id` |
| `from` | string | 否 | 来源键，命中本机黑名单则跳过 |
| `provider` | string | 否 | 提供方 id，参与门控、优先级、样式层 |
| `channel` | string | 否 | 渠道 id，参与门控、内置样式、展示名 |
| `flags` | object | 否 | 单条覆盖与交互能力，见 §5 |
| `repeat` / `loopRemind` | bool | 否 | 循环提醒别名，等价 `flags.loop` |
| `intervalSec` | int | 否 | 循环间隔秒，缺省 60 |
| `styleForm` / `styleSeverity` / `emphasize` | — | 否 | 单条样式覆盖，等价写进 `flags` |

未知字段一律忽略；调用方不得依赖“发错字段会报错”。

## 4. 形态与级别

### 4.1 `kind` → 形态

| `kind` | 形态 | 说明 |
|---|---|---|
| `island` | Capsule | 顶部胶囊 |
| `popup` / 空 / 未知 | Centered | 屏幕居中卡片，安全默认 |
| `fullscreen` | Fullscreen | 全屏遮罩 |
| `banner` | Banner | 顶部通栏，单行长文案 |
| `mini` | Mini | 右下角角标，轻状态 |
| `danmaku` | 弹幕 | 字幕式横向滚动，同时进托盘留存 |
| `loop` | 循环提醒 | 走循环分支，强制 Centered + 确认 |

### 4.2 四档级别

| 级别 id | severity 别名 | 默认时长 | 优先级 |
|---|---|---|---|
| `notice` | 空/未知 | 5 s | 4 |
| `remind` | `remind` / `reminder` | 6 s | 3 |
| `warning` | `warning` / `warn` / `inform` / `alert` | 8 s | 2 |
| `urgent` | `urgent` / `emergency` / `error` / `danger` | 10 s | 1 |

`flags.styleType` 只补 `severity`，**不决定形态**；形态由 `kind`/`styleForm` 决定。
未知 severity 回落 `notice`，不得报错。

### 4.3 覆盖链

```
单条 flags / params > 提供方层 > 用户全局 > 渠道内置 > 硬默认
```

- `styleForm` 合法值：`capsule|centered|fullscreen|banner|mini`；非法值不覆盖，不抹空。
- `styleDurationMs` 覆盖时长；`0` 表示常驻（到手动关闭 / `endAt`）。
- `emphasize=true` 强制 `fullscreen`，但**不自动开声音**。
- `flags.confirm` / `emergency_confirm` / `topmost` 且原形态为 Capsule → 升 Centered；Fullscreen 保持。
- `loop` 分支强制 Centered + 确认，即使 `kind=fullscreen`。
- Banner / Mini 带 confirm **不升级**，按钮行可能溢出；调用方应自行选 Centered。

## 5. `flags` 字段

| 字段 | 类型 | 语义 |
|---|---|---|
| `severity` | string | 四档级别/别名，见 §4.2 |
| `styleType` | string | `notice|remind|warning|urgent`，仅补 severity |
| `styleForm` | string | 形态覆盖 |
| `styleSeverity` | string | 级别覆盖 |
| `styleIcon` | string | 图标名覆盖 |
| `styleDurationMs` | int | 时长覆盖，`0` 常驻 |
| `emphasize` | bool | 强调：强制全屏 |
| `sound` | bool | 提示音，默认关 |
| `speech` / `speech_enabled` / `tts` | bool | TTS 朗读，默认关 |
| `noHistory` | bool | 不进通知中心 |
| `confirm` | bool | 需要学生点确认；带二次回执 |
| `replies` | string[] | 快捷回复话术；与「确认」一起成按钮行 |
| `emergency_confirm` / `topmost` | bool | 紧急：不自动关、置顶，需确认 |
| `loop` / `repeat` / `loopRemind` | bool | 循环提醒 |
| `intervalSec` / `interval_sec` | int | 循环间隔秒 |
| `endAt` | number | 绝对结束时刻（epoch ms）；仅纯展示生效 |
| `styleDurationMs` 与 `endAt` 同时给时，`endAt` 优先 | — | — |

## 6. 门控顺序（被控端）

```
考试激活
→ 本机 notifyEnabled 总开关
→ params.from 黑名单
→ provider / channel 注册表
→ 样式覆盖链
→ 灵动岛展示
```

- 命中考试/黑名单/提供方 → 设备回执 `skipped`，**不是 `failed`**。
- 本地 `notifyEnabled` 总开关当前返回普通错误串（落成 `failed`），属实现偏差，见 §7。
- 远控期间检测到 `g_remoteControl` → 不走岛，改走托盘气泡。
- 插件 `island_show` 是旁路：只受插件开关、令牌桶、标题/正文长度约束，
  不经过考试/总开关/提供方门控；`emergency` 强制 false；标题加 `[插件名]` 前缀。
- 插件 `notify(params)` 走完整门控链。

## 7. 回执状态

设备 wire result：

| result | 含义 |
|---|---|
| `done` | 已执行并展示（或已进入展示队列） |
| `skipped` | 被门控静默丢弃，属正常策略结果 |
| `failed` | 参数/执行失败，带 `error` |
| `confirmed` | 用户在确认/快捷回复后触发的**二次回执**，带 `confirmed:true` 与 `reply` |

云端查询面每个回执至少有 `uid`、`state`、`result`。
**规范要求**：`skipped` 必须保留为 `skipped`，不得归并为 `failed`。

> 实现缺口（2026-11-29 冻结时登记，同日已修源码，生产待发布）：
> 1. 设备 `notify_entry.cpp` 本地 `notifyEnabled` 关闭返回普通错误串，被 `execute_notice.cpp`
>    落成 `failed`；已改为 `skipped:notify-disabled-by-local-setting`。
> 2. 云端 `registry.js` 只放行 `done/started/confirmed`，`store.js` 把非 `done`
>    一律落成 `failed`；已放行 `skipped`，并让 `done/confirmed` 落成 `done`。
> **发布前生产仍可能把 `skipped` 显示成 `failed`**；修复后必须用
> `tests/unit-skipped-receipt.mjs` + 真机门控回执复核，不得只凭单测宣称已通。

## 8. 错误码

| HTTP | ecode | code | 触发 |
|---|---|---|---|
| 400 | `CM1002` | `CMD_PARAM_INVALID` | 缺 `uid`/`action`，或请求体不是合法 JSON |
| 401 | `AU1003` | `TOKEN_INVALID` | 缺令牌/无效/过期/无权访问管理面 |
| 403 | `PV4002` | `NO_DEVICE_PERMISSION` | 目标不在令牌 scopes |
| 409 | `DV3001` | `DEVICE_OFFLINE` | 设备离线或不存在 |
| 409 | `DV3002` | `HEARTBEAT_TIMEOUT` | 写入连接失败/心跳超时 |
| 400 | — | — | `GET /api/instructions/notice` 缺 `notice_id` 或非数字 |

调用方按 `ecode` 判断，不按 `error` 文案；`error` 只用于人读。

## 9. 兼容规则

1. **v1 内只追加**：新增可选字段、错误码、端点；不删不改既有字段语义。
2. 客户端必须忽略未知响应字段；服务端必须忽略未知可选请求字段。
3. 未知 `kind` 回落 Centered；未知 severity 回落 notice；未知 `styleForm` 不覆盖。
4. 老调用方只发 `kind/title/content/seconds` 时，输出必须与 v1 冻结前一致。
5. 任何破坏性改动（删字段、改类型、改 `sent` 语义、改形态映射）→ **v2**，v1 至少保留一个 beta 周期。

## 10. 验收

```bash
# 门禁：端点/错误码/字段仍在源码里
node scripts/check-contracts.mjs

# 通知确认回执链路回归（隔离实例）
cd Stelarith-cloud
node tests/regression-confirm-receipt.cjs 8095

# 回执状态语义（skipped / confirmed / failed）
node tests/unit-skipped-receipt.mjs
```

人工验收至少覆盖：在线发送 200、离线 409 DV3001、越权 403 PV4002、
缺 title 的 failed 回执、confirm 的 confirmed 二次回执、`notice_id` 对账。

## 11. 代码真源

- `Stelarith-cloud/src/index.js`（`POST /api/instructions`、`GET /api/instructions/notice`）
- `Stelarith-cloud/src/registry.js`（下发、回执、归属校验）
- `Stelarith-cloud/src/store.js`（落盘、`receiptsByNotice`）
- `Stelarith-control-qt/src/notify/notify_entry.cpp`（`notifyFromParams`）
- `Stelarith-control-qt/src/notify/NotifyStyle.h`、`NotifyTypes.h`
- `Stelarith-control-qt/src/notify/provider_registry.cpp`
- `Stelarith-control-qt/src/action/execute_notice.cpp`（`notify` 回执）
- `Stelarith-control-qt/src/plugin/pluginhost.cpp`、`plugin_api_bridge.cpp`

## 12. 不在本契约内

- 开发者 Wiki 的排版、示例文案、页面交互。
- 管理端“发送通知”表单字段顺序与默认值。
- 通知中心历史保留策略、托盘气泡样式。
- 插件清单、插件安装/权限模型（另有插件协议）。
- 本地 `schedule_notify` / 自动化规则 / 课表渠道的完整字段（它们复用 notify，但另有入口契约）。
