# 校区 / 设备数据模型与 API v2.1 · 冻结契约

> 状态：**FROZEN** ｜ 版本：**v2.1** ｜ 冻结日期：**2026-11-29**
> 规范面：数据模型语义、归属权威、设备生命周期、已上线读写端点。
> 详细字段与迁移记录：`docs/校区与设备-数据模型与API-v2-2026-11-28.md`（下称“详规”）。
> 冲突时：**本契约的语义条款优先**；列名/DDL 以详规与生产库为准。

## 0. 冻结边界（先看这条）

**冻结的是“已经上线或已落库的 v2.1 面”**，不是把详规里所有设想一次性承诺。

| 面 | 状态 | 说明 |
|---|---|---|
| `org.db` 既有表扩展 + `seat/assignment/invite` | 冻结 | 详规 §1.1–1.6 |
| `devices` 扩列 + `asset_kind/lifecycle` | 冻结 | 详规 §1.7、§7.7 |
| `device-state.db` 两张表 + 待办语义 | 冻结 | 详规 §7.2–7.5 |
| `/api/org/*` 组织读写 | 冻结 | 源码 `org-api.js` 已在线 |
| `/api/device/bind-class`、`/api/class/unbind`、`/api/class/bind` | 冻结 | 归属写入口 |
| `/api/devices` 基础字段 | 冻结 | 身份/在线/版本/班级/用途 |
| `campus` / `todoOpen` / `assetKind` / `className` 出口字段 | 冻结目标 | 生产已按详规 §7.6–7.7 打补丁；**本地源码尚未合入**，见 §6 |
| 详规 §3 的 8 个 `/api/admin/*` 端点 | **不冻结** | 设计保留，未实现前不构成承诺 |
| Web 版式、Qt 页面结构 | 不冻结 | 属 UI，另行治理 |

## 1. 命名与身份（硬约束）

1. `uid` 唯一、全小写，结构 `<role>_<school>[_<campus>]_<cohort>[_<class>][_<seat>]`；
   `role ∈ {class, admin, test}`。禁止出厂主机名、昵称、单字母、无前缀测试名。
2. `uid` 的 school 段以 **`campuses.school_code`** 为准；`campuses.id` 只是本地 slug，
   **不得**出现在新 uid 里。
3. `campus_classes.class_code` 是班级唯一键；一个 `class_code` 只能挂一个校区。
4. `devices.class_code` 是**当前归属快照**，历史一律进 `assignment`；禁止把历史只留在 `devices`。
5. 改 `uid` = 新增记录 + 24h 内删旧行；旧行删除前必须导出 csv。不做原地改名。

## 2. 数据模型语义

### 2.1 校区

- `campuses` 至少：`id`、`name`、`short_name`、`school_code`、`region`、`capacity`、`status`。
- v2.1 扩列：`address`、`owner_name`、`owner_phone`、`capacity_device`、`note`。
- `status` 缺省 `active`；停用校区不删行，不自动迁移其班级。
- `school_code` 在该租户内唯一；有设备挂靠时改 `code` → `409 CODE_LOCKED`。

### 2.2 班级与席位

- `campus_classes`：`class_code` 唯一；扩列 `head_teacher_uid`、`status`。
- 旧 `seat` 列**语义未定、全空、不启用、不复用**；席位只认新表 `seat`。
- `seat(class_code, seat_no)` 主键，`seat_no ∈ 1..3`，`status ∈ open|occupied|closed`。
  - `seat_no=1` 必须 `uid` 非空且 `devices.role='classroom'`。
  - `seat_no=2/3` 允许空（角色席位）。
  - 班级归档 → 三席全部 `closed`。
- 班级移动/移交 = 旧 `assignment` 写 `effective_at` + 新归属写入；不得只改 `devices.class_code` 不留痕。

### 2.3 设备

- `devices` 扩列：`seat_no`、`fingerprint`、`model`、`serial`、`location`、`campus_id`、
  `lifecycle`、`review_due_at`、`service_until`、`warranty_until`、`note`。
- `lifecycle ∈ provision|bound|active|review_due|suspended|retired`。
- `asset_kind ∈ classroom|dev|personal|unclassified`，缺省 `unclassified`。
  - `classroom` = 真教室资产；`dev` = 开发/测试机；`personal` = 办公/个人机。
  - **`retired` 只表达真退役**，不再用来表达“不是教室资产”。
- 退役只置 `lifecycle='retired'` + `retired_at`，**不物理删行**；删行会丢审计线索。
- 台账行是身份真源；`/api/devices` 是在线视图，不是资产清单。

### 2.4 设备状态与待办

- `device_state(uid PK, uptime_sec, agent_version, config_hash, prev_config_hash,
  config_changed_at, self_class_code, seat, heartbeat_ms, raw, first_at, updated_at)`。
- `device_todo(id PK, uid, kind, severity, detail, owner, status, created_at, updated_at,
  campus_id, due_at, escalated_at)`；`(uid, kind) WHERE status='open'` 唯一。
- 差异规则：
  - `class_mismatch`：云端归属与 `selfClassCode` 都非空且不同 → 开/更新一张 open。
  - 自愈：两者恢复一致 → 自动 `done`，不靠人工点。
  - `config_flapping`：6 小时内 `configHash` 第二次变化 → 开一张 open；单次漂移只记时间点。
- `due_at = 创建时间 + 24h`；每 10 分钟扫一次，到点未处理 → `severity='error'` + `escalated_at`，
  幂等，已升级不重复升级。
- 心跳 10s 一条，不得每跳开一张单。

### 2.5 归属权威

- **云端台账优先**：设备重连自报 `classCode` 只在云端为空时采纳；自报空串不能清空台账。
- 在线下发 `class-bound` 后，设备写本地 `classcode.txt`；两端收敛，不需要人工介入。
- `class_mismatch` 只在“下发未到 / 下发失败 / 老版本不认下发”窗口出现，不能靠它当主同步机制。
- 归属写入口唯一实现：`bind-api.bindDeviceCore`（权限 → 租户 → 归一 → 落 class-dir/台账 →
  在线下发 → 审计 `device.bind`）。禁止新建第二套绑班逻辑。

## 3. 已上线 API 面

### 3.1 组织（`org-api.js`）

| 方法 | 路径 | 说明 |
|---|---|---|
| GET | `/api/org/campuses` | 校区统计 + `unassigned` 未归属班级对账 |
| GET | `/api/org/classes` | 班级清单 |
| GET | `/api/org/campus?id=` | 单校区 |
| GET | `/api/org/class?classCode=` | 单班组织归属 |
| POST | `/api/org/class/list` | `{campusId?}` → 班级清单 |
| POST | `/api/org/member/list` | `{campusId?}` → 成员清单 |
| POST | `/api/org/my-campus` | `{uid?}` → 该用户校区 |
| POST | `/api/org/parse-uid` | `{uid}` → 解析结果 |
| POST | `/api/org/resolve` | `{uid}` → 设备组织归属 |
| POST | `/api/org/campus/upsert` | 写权限：平台超管/校级管理员/班主任 |
| POST | `/api/org/campus/delete` | 同上 |
| POST | `/api/org/class/attach` | 挂班到校区 |
| POST | `/api/org/class/detach` | 摘班 |
| POST | `/api/org/class/move` | 跨校区移动，写原因 |
| POST | `/api/org/member/join` | 加成员 |
| POST | `/api/org/member/leave` | 移除成员 |

- 租户一律取 `ident.tenantId`，**绝不读请求体 `tenantId`**。
- 写操作缺角色 → `403 AU1003`；业务冲突 → `409`；参数错 → `400`。
- 详规 §3 的 `/api/admin/campus/*` 等 8 个端点属于**未来设计**，不在本契约内。

### 3.2 设备归属

| 方法 | 路径 | 说明 |
|---|---|---|
| POST | `/api/device/bind-class` | `{uid, classCode, className?}`；写操作过重认证门 |
| POST | `/api/class/unbind` | `{classCode, uid}`；解绑后台账 `class_code=''` |
| POST | `/api/class/bind` | 班级域绑班，内部同样走 `bindDeviceCore` |

- 绑定成功：台账 + 内存 + 在线下发 `class-bound` + 审计 `device.bind` 同时生效。
- 解绑：台账存空串 `''` 而非 NULL；SQL 统计必须按 falsy 处理。
- 不允许在页面层直接写 `devices.class_code` 或复制一套绑定逻辑。

### 3.3 设备状态 / 待办

| 方法 | 路径 | 说明 |
|---|---|---|
| GET | `/api/admin/device-state` | `?uid=` 单台；`?status=` 过滤；`?campus=` 只看该校区 |
| POST | `/api/admin/device-state/todo/ack?id=` | 人工完成，写审计 `device_state.ack` |

- 平台超管/全权看全量；带 scopes 的校区/班级身份只读自己范围；空 scopes → `403`（fail-closed）。

### 3.4 设备分类

| 方法 | 路径 | 说明 |
|---|---|---|
| POST | `/api/admin/device-asset-kind` | `{uid, kind}`；白名单四值；写台账 + 内存 + 审计 |

- 一次写三处必须一致：`devices.asset_kind`、`knownDevices`、`auditAction('device.asset_kind')`。
- 只改库不改内存 → 列表要等重启才变，视为未完成。

### 3.5 `/api/devices` 出口

基础字段冻结：`uid`、`name`、`classCode`、`tenantId`、`role`、`version`、`online`、
`connectedAt`、`lastSeenAt`、`lastSeenAgoSec`、`framesIn`、`bytesIn`、`heartbeatsIn`、
`lastFrameAt`、`lastError`、`caps`、`actions`、`env`、`nameConflict`。

v2.1 目标追加：`assetKind`、`className`、`campus{id,name,short}`、`todoOpen`。
- 归属查不到 → `campus=null`，页面显示“未挂校区”，**不编造**。
- `assetKind` 重连必须保留，否则一重连就丢分类。
- `retired` 行不进列表，但行保留。

## 4. 不变量（违反即回归）

1. 一个 `class_code` 只挂一个校区；一个 `campus` 内 `class_code` 不重复。
2. `seat_no=1` 只能是 `role='classroom'` 的占用席位；空席位不得伪造 uid。
3. 退役不删行；`retired` 不等于“非教室资产”。
4. 云端归属优先于设备自报；自报不得清空云端归属。
5. 归属历史必须在 `assignment`；`devices.class_code` 只是快照。
6. 待办同一 `(uid, kind)` 只能有一张 open；恢复一致自动 done。
7. `asset_kind` 四值封闭，未知值拒绝，不落 `unclassified` 以外的默认猜测。
8. 审计动作名固定：`device.bind`、`device.retire`、`device.asset_kind`、`device_state.ack`、`campus.update`、`class.create`。

## 5. 兼容与变更

- v2.1 内只允许**加列、加可选字段、加端点**；不改列语义、不改默认值、不删字段。
- 加列必须可空或有默认值；老库启动时幂等 `ALTER`，失败只降级不崩。
- 任何改 `uid` 规则、改 `class_code` 唯一性、改归属权威、改 `asset_kind` 值域 → **v3**。
- 详规 §3 的 8 个 admin 端点实施时必须另写契约增量，不得直接塞进 v2.1。

## 6. 冻结时的实现状态（如实记账）

以下三项在**生产**已按详规上线，但**本地 `Stelarith-cloud` 源码未见对应改动**，
只有 `scripts/patch-*-20261128.py` 补丁脚本：

| 项 | 生产 | 本地源码 | 处置 |
|---|---|---|---|
| `device-state` 路由 | 已上线 | 未见路由 | 晋升稳定版前必须把补丁合入源码并提交 |
| `asset_kind` 透出/写入口 | 已上线 | 未见字段 | 同上 |
| `campus/todoOpen/className` 出口 | 已上线 | 未见字段 | 同上 |

- 这是**真源缺口**，不是“文档没写全”。
- 在源码补齐前，`scripts/check-contracts.mjs` 只校验组织端点与基础设备出口，
  不把三项“目标字段”当作已存在，避免门禁假绿。
- 补齐后应删除本节的“源码未见”，并把门禁升级为字段级检查。

## 7. 验收

```bash
node scripts/check-contracts.mjs
```

人工至少覆盖：
- 新建校区 → 挂班 → 绑设备 → 列表显示“校区 · 班名”。
- 设备重连自报旧班 → 台账仍保持云端班。
- 解绑 → 班级变空、`class_code=''`、审计 `device.bind` 落账。
- 退役一台测试机 → 列表消失、台账行仍在、审计 `device.retire` 可查。
- 造 `class_mismatch` → 开单；改回一致 → 自动 done。
- 待办到 24h → 升 `error`；再次扫描不重复升级。

## 8. 代码真源

- `Stelarith-cloud/src/org-api.js`、`org-store.js`
- `Stelarith-cloud/src/bind-api.js`、`class-admin-classes.js`
- `Stelarith-cloud/src/device-state.js`
- `Stelarith-cloud/src/device-ledger.js`、`registry.js`
- `Stelarith-cloud/src/index.js`（`/api/devices`、`/api/device/bind-class`、`/api/class/unbind`）
- `Stelarith-cloud/scripts/migrate-asset-kind-20261128.py` 及 `patch-*-20261128.py`
