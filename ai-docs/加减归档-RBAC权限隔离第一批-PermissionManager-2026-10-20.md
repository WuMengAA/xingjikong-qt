# 加减归档 · RBAC 权限隔离（第一批：前端 PermissionManager）

> 日期：2026-10-20 · 仓库：Stelarith-viewer-qt · commit `5883812`（push outer `ab2b8d9→5883812`）
> 背景：用户长文《权限与数据隔离》要求「千人千面 / 数据隔离」；明确点名「先让 AI 把 PermissionManager 的 C++ 类写出来」。
> 本批只交付**前端镜像层**（管理端 C++），云端脱敏 + checkPermission 中间件 + 管理端改每用户票鉴权为后续批次。

## 0 地基盘点（开工前）

- **云端 `src/perms.js` 已有真源**：`identityFromAuth / canAccess / filterDevices / isPlatformAdmin`；`index.js` 在 15+ 端点内联调用 `canAccess` 做**按班级行级过滤**（scope 类型 class/grade/school 前缀覆盖）。
  - 缺：① **字段脱敏**（老师不拿 IP/MAC）；② 集中式 `checkPermission` 中间件（现在是逐端点内联）。
- **管理端（viewer/control）当前用静态全权令牌 `CLOUD_VIEWER_TOKEN`（Bearer）** 连云端 ⇒ C++ 侧**尚未接收每用户角色**。per-user 的 scopes/roles 仅当管理端以「站点签发的每用户 viewer 票」鉴权时才生效。
- **C++ 侧原本完全没有用户/角色体系**（control 的 `permissions` 是插件能力声明 island/notify/settings，与 RBAC 无关）。
- 结论：PermissionManager 是**新地基**（非在烂地基叠补丁），语义须逐字镜像 `perms.js`。

## 1 新增文件

| 文件 | 行数 | 职责 | 来源 / 行为差异 |
|---|---|---|---|
| `src/permission_manager.h` | 82 | 前端权限镜像层类声明（Qt QObject，QML 可访问） | 全新。镜像 `perms.js`：身份 `{uid,schoolId,roles,scopes}`；行级 `canAccess(classCode)`；脱敏 `maskedDevice/maskDevices`；组件级 `can(cap)`（deny-by-default）。Q_PROPERTY `roles/isPlatformAdmin/fullAccess`。 |
| `src/permission_manager.cpp` | 124 | 上述方法实现 + 内置 `roleCaps()` 策略表 | 全新。`scopeCovers` 用 `class` 精确 / `grade|school` 前缀 `startsWith(id+"_")` 覆盖，与 `perms.js` L55-61 逐字一致。`shouldMask()` = `!m_full && !isPlatformAdmin`（平台超管/全权不脱敏）。 |
| `src/permission_manager_test.cpp` | 156 | 独立单测（39 断言，纯逻辑，不依赖事件循环） | 全新。覆盖：未鉴权/全权/平台超管/老师精确/grade/school 层级/脱敏/助教最小化/未知角色默认拒/重连换票。 |

## 2 修改的既有文件

| 文件 | 改动 | 为什么 |
|---|---|---|
| `CMakeLists.txt` | `qt_add_executable` 源清单加 `permission_manager.h/.cpp`；末尾加 `perm_test` 目标（`option(STE_BUILD_PERM_TEST OFF)` 默认关） | 编进 app；独立单测不污染主构建。 |
| `src/viewerbackend.h` | 前向声明 `PermissionManager`；`public` 加 `setPermissionManager(PermissionManager*)`；`private` 加 `PermissionManager *m_perms = nullptr` | 持有镜像层裸指针（生命周期由 main 托管）。 |
| `src/viewerbackend.cpp` | ① `#include "permission_manager.h"`；② `onTextMessage` 的 `authed/auth-ok` 分支注入 identity（读 `pay.identity`，无则 `setFullAccess()`）；③ `refreshDevices` 落表前 `m_devices = m_perms ? m_perms->maskDevices(full) : full` | 鉴权回执带 identity 时按角色裁剪；落表前脱敏兜底。**m_devLedger 保留原始值**（内部按 uid 路由），仅展示数组脱敏。 |
| `src/main.cpp` | `#include "permission_manager.h"`；`ViewerBackend backend` 前构造 `PermissionManager perms` 并 `backend.setPermissionManager(&perms)`；`engine.rootContext()->setContextProperty("perms", &perms)` | QML 以 `perms.can("device:ip-view")` 做组件级鉴权；声明顺序保证逆序析构不悬垂。 |

> **向后兼容铁证**：当前生产管理端走静态全权令牌 ⇒ `auth-ok` 不带 `identity` ⇒ 走 `setFullAccess()` ⇒ `shouldMask()=false` ⇒ **脱敏不触发、canAccess 全过**。行为与改造前完全一致，零回归。

## 3 删除文件

无。

## 4 端点 / 接口迁移对照

| 维度 | 改造前 | 改造后 |
|---|---|---|
| 设备敏感字段（ip/mac） | 老师/助教也能在前端看到 | 非平台超管/非全权 ⇒ 展示数组剥离（最终以云端脱敏为准） |
| 组件可见性 | 无角色概念 | QML 用 `perms.can("cap")` 控制（deny-by-default） |
| 身份来源 | 无 | 云端 `auth-ok` 回执 `identity` 注入（待云端补发） |

## 5 验证证据

- **单测（命令 + 数字 + 结论）**：`python scripts/_build_perm_test.py` ⇒ 编译（moc + cl `/permissive- /std:c++17 /Zc:__cplusplus`）+ 运行 ⇒ **`ALL PASS (39 checks)`**，退出码 0。
- **全工程增量构建**：`python scripts/_build_viewer.py` ⇒ `viewer-qt` **exit 0**；`build/.../permission_manager.cpp.obj`(16:02) / `main.cpp.obj`(16:02) / `viewerbackend.cpp.obj`(16:01) 均晚于源码 mtime ⇒ 三个 TU 重编、exe 链接通过（链接能过即证明 `PermissionManager` 符号已编入）。
- **门禁/风格**：未引入禁用词；`PermissionManager` 命名不与既有 `permOk`/`permissions`（插件能力）冲突。

## 6 明确声明「未验证 / 待下一批」

- ⚠️ **QML 运行时冒烟未做**：`perms` 单例已挂，但尚无 QML 调用 `perms.can(...)` 做差异化布局（AdminDashboard/TeacherDashboard/AssistantMinimalView）——这是「前端界面隔离」的下一步，需配合设计。
- ⚠️ **云端未补发 identity**：`auth-ok` 目前不含 `identity` 字段 ⇒ 生产管理端仍走 `setFullAccess()`，脱敏/角色裁剪**本地已就位但不会触发**，直到云端在 `auth-ok` 回执带 `identity`（需站点签发每用户 viewer 票）。
- ⚠️ **云端子批未做**：① `listDevices` 响应字段脱敏（ip/mac 对 teacher/assistant 剥离，最终安全边界）；② 集中式 `checkPermission` 中间件（替代 `index.js` 15+ 处内联 `canAccess`）。
- ⚠️ **control（被控端）侧未做**：长文提到的 `BackendClient::onDevicesReceived` 按角色过滤——经核实该接收点在**管理端 `ViewerBackend::refreshDevices`**（已本批接），被控端本身不渲染设备列表，故本批不涉及 control。
- ⚠️ **未发版**：生产安装目录 `C:\Program Files\Stelarith\` 仍是 0.6.46，本批仅入库 + push bare，未部署。

## 7 后续批次（等点头）

1. 云端 `auth-ok` 回执补 `identity`（接站点 claims）；管理端改「每用户 viewer 票」鉴权（替代静态令牌，才能真拿到 roles/scopes）。
2. 云端 `listDevices` 字段脱敏 + `checkPermission` 中间件。
3. QML 差异化布局：用 `perms.can(...)` 实现 Admin/Teacher/Assistant 三档界面（组件级鉴权 + 布局级隔离）。
