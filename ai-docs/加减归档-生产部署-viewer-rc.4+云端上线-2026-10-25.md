# 加减归档 · 生产部署（发布中心 P1 + 教室小工具 + 运行时修复）

> 日期：2026-10-25 ｜ 范围：viewer rc.4 发版 + 云端重启上线 + 被控端 rc.5 复核
> 授权：用户 10:15「① viewer 0fad104 + control rc.5 现在推 outer；生产部署授权」

---

## 一、先纠正一个事实（避免冒领）

**被控端（control-qt）生产安装不是我部署的。** 09:25 并行线已把 rc.5 构建换进
`C:\Program Files\Stelarith\`（exe mtime 09:25、sha256 `7c123204…`、内含
`blackboard-card` UTF-16 字面量、内含 `0.6.47-rc.5`），OTA（ota.json/ota-rc.json）
09:29 已发布 agent rc.5。我这一轮对它是**复核**：字符串级确认 rc.5 + 黑木板卡在包内，
云端重启后设备 `N7-20091211` 重连注册成功。

我实际做的三类事：① 推送 viewer/control 到 outer；② viewer 运行时验证 + 修 3 个
真缺陷 + 出 rc.4 包并发布 OTA；③ 重启云端让 b70b434/8155f90 代码生效 + qml-patch 轮换。

---

## 二、新增文件

| 路径 | 行数 | 职责 | 入库 |
|---|---|---|---|
| `Stelarith-viewer-qt/scripts/_class_publish_probe.qml` | 259 | 发布中心 + 课堂工具的 QML 运行时探针（33 断言，10 节） | 否（探针，同 `_class_member_probe.qml` 惯例留工作树） |
| `Stelarith-viewer-qt/dist/stelarith-viewer-setup-0.6.47-rc.4.exe` | 23,767,658 B | viewer rc.4 安装器（NSIS） | 否（dist 不入库；已落 cloud `assets/pkg/`，该目录 gitignore） |

## 三、修改的既有文件

| 路径 | 改动 | 为什么 |
|---|---|---|
| `viewer/qml/Main.qml` | +7/−2 | `actionLabel` → `pickActionLabel`。**新加的函数与 726 行既有 actionLabel 重名 ⇒ QML Duplicate method name ⇒ 整页不加载、进程退出**（0fad104 引入，静态检查与门禁全绿） |
| `viewer/qml/shell/MainWindow.qml` | +3/−3 | `runBulk` 的 label 取用改调 `pickActionLabel`（同上） |
| `viewer/qml/pages/class/ClassToolPane.qml` | +1/−1 | 静音按钮 `icon:"volume-x"` 图标集不存在 → `"ban"`（实存 48 件之一） |
| `viewer/qml/pages/class/ClassAdminPane.qml` | +3/−1 | 标题图标 `settings-2` 不存在（既有缺陷）→ `settings` |
| `viewer/CMakeLists.txt` | +1/−1 | `VIEWER_VERSION` rc.3 → rc.4 |
| `viewer/src/main.cpp` | +1/−1 | `kViewerVersion` rc.3 → rc.4（配置期一致性检查通过） |
| `cloud/assets/qml-patch/latest.json` | +4/−4 | 清单 → `e55906b-db6f27`（104 文件 / 1,338,387 B） |
| `viewer/scripts/_build_class_admin_probe.py` | 改 | 一次跑 admin+publish 两个探针（聚合退出码）；文档补退出码语义 |
| `viewer/scripts/_class_admin_probe.cpp` | 改 | FakeAdmin 补 `publish(code,type,title,body)` 记录调用参数 |

## 四、删除的文件

| 路径 | 可否恢复 |
|---|---|
| `cloud/assets/qml-patch/3497eb3-322cf1.zip`（1,307,112 B，上一个服务包） | 可——`git` 历史里有；重启云端会按当前 viewer 树重打 |
| `cloud/assets/qml-patch/m3c4ac661-322cf1.zip`（1,330,021 B，更早） | 可（同上，git 历史） |
| `cloud/assets/qml-patch/1bfdcb2-322cf1.zip`（未跟踪，我上轮产物） | 可——由 viewer 树重新打包 |
| `viewer/dist/stelarith-viewer-setup-0.6.47-rc.3.exe` 等旧件 | 未动 |

> 并行线的 `m42c2214e-322cf1.zip`（未跟踪、清单未引用）**保留未动、未提交**——不替别人处置。

## 五、端到端改动对照

| 面 | 旧 | 新 |
|---|---|---|
| 云端 `/api/class/publish` | 运行中进程代码停在 10-24 21:35（早于 b70b434/22:56）⇒ 路由不存在 | 重启后路由存在：无令牌 POST 返回 `AU1001 TOKEN_INVALID`（401 语义，非 404） |
| 云端 qml-patch | 清单 `1bfdcb2-322cf1`（10-24 23:34 打包） | `e55906b-db6f27`（含修复后的 Main.qml；服务对象=Android qml-live，桌面端不读，见 main.cpp `#if Q_OS_ANDROID`） |
| viewer OTA | stable/rc 清单均为 viewer `0.6.47-rc.3` | 两清单均为 `0.6.47-rc.4`，sha256 `47a49851…` |
| 生产 agent | `0.6.47-rc.5`（09:25 并行线已换） | 不变；复核含 rc.5 + blackboard-card |

## 六、验证证据（实跑）

| 证据 | 命令/方式 | 结果 |
|---|---|---|
| 冒烟（修复前） | `viewer-qt.exe -platform offscreen` | **启动即退出**：`Main.qml:901 Duplicate method name` → 整页加载失败 |
| 冒烟（修复后） | 同上，计时 22s | 存活 22s，页面初始化/切换正常，版本横幅 `0.6.47-rc.4` |
| 运行时探针 admin | `python scripts/_build_class_admin_probe.py` | `[RESULT] bad=0`（回归无退化） |
| 运行时探针 publish | 同上（第二段） | `[RESULT] bad=0`，33 断言全过（类型四选/空校验/发布参数 trim/发送中防连点/失败保留内容/成功复位/未订阅禁用/课堂工具 7 按钮→批量 id + picked 只含本班在线/无在线报错）；另含 ClassDashboard/ClassActionPane/ClassPortraitStack 编译检查 |
| 图标全树比对 | 提取 qml 树 `name:/icon:"…"` vs `resources/icons/*.svg` | 缺失 0（48 件全命中） |
| 构建 | `python scripts/_build_viewer.py` | 首次失败（残留 viewer 进程占用 exe → LNK1104；opus obj 一次 Permission denied=AV 瞬时）；按 PID 清进程后 `[2/2] Linking`，exit 0 |
| 包内容 | `7z l` + `7z e -so … qml/Stelarith/Main.qml` | 含 `viewer-qt.exe`(3,253,248 B)/`ClassPublishDialog.qml`/`ClassToolPane.qml`；包内 Main.qml 含 `pickActionLabel` ×2 ⇒ 修复确在包内 |
| oauth 修复是否编入 | exe 字符串比对 | `application/json` ×1、`application/x-www-form-urlencoded` ×0 ⇒ 并行线 e55906b 已编入 |
| OTA 发布 | `publish-release.mjs publish`（stable + rc 各一次） | 公网自验 `v0.6.47-rc.4，sha256 一致`；`check` 全量体检：agent rc.5 ✓ / viewer rc.4 ✓「包内容齐」 |
| 云端重启 | `python scripts/_restart_cloud.py` | 旧 pid 30004 退出 → 新 pid 24276，`RESULT: UP`；日志 `qml-patch 就绪 ve55906b-db6f27（104 文件）` |
| 设备接入 | cloud-service.log | 重启后 `设备已注册并连上 uid=N7-20091211`、`设备重连：补发未回执指令`、`CIMS 课表已下发` |

## 七、未验证 / 风险（诚实记账）

1. **真机安装/升级未验**：rc.4 安装器只在离屏跑过，没在老师机上走过「首装 / 覆盖升级 /
   viewer.env 保留」三条路径；OTA 自更新链路也没实弹。
2. **桌面观感未验**：离屏无字体（`QFontDatabase` 警告）、无 HWND；发布弹窗/课堂工具
   的实际排版需要人眼过一遍。
3. **真实班级发布未验**：`/api/class/publish` 只验到「路由存在 + 鉴权拒绝」，
   带真令牌发一条到真教室机、被控端弹窗/跑马灯的实际效果未验。
4. **并行线交错**：viewer HEAD 现为 `e55906b`（并行线 oauth 修复，10:25 提交），
   它被我的 rc.4 编译带入（字符串已证）；该修复的 Win7 实弹结论由并行线背书，我没复验。
5. **本机出现两个 agent 进程**：pid 35944（生产目录，09:39 起）+ pid 37932
   （`control-qt/build/` 下，10:29:38 起，低 CPU）。后者不是我起的，**未动**；
   若是并行线探针请自行收尾，双实例同 uid 会各推一路流。
6. **既有错误未修（只报）**：云端日志持续 `action=classisland_apply_profile result=failed`
   （CIMS 课表 apply 在被控端失败，与本批无关）。
7. 产出包 `产出包-2026-10-25/` 是 09:30 快照，**不含本轮** 7ecfbcc / 083ae66 / 215251c
   与部署动作；需要刷新时说一声。
