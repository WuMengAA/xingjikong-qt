# Stelarith-xingjikong-qt · 项目速查
> 细节见 `.workbuddy/memory/YYYY-MM-DD.md`（交接优先读当日日志）；批次全账见根目录 `加减归档-*.md`。**本文件只追加/定点替换，禁止整份回写**（11-01 血案：拿上下文压缩版覆盖丢了新内容；改完 grep 关键小节确认在）。

## 0 铁律
- 裁决序：**生产事故 > 用户点单 > 已就绪未接线 > 战略**；属实 bug 直接修同轮闭环。
- **只改三工程** {cloud,control-qt,viewer-qt}；`D:\Stelarith\` 同名三份是 bare 远端只 push；meta 根仓无 remote；shared-qml 随 meta 提交。
- **顺带发现 ≠ 点单**：只报清单；复制只 cp 不 mv；**提交路径限定（永不 `-A`），必看 `git diff --cached --stat`**（commit 提交整个 index，两次血案）；跨线用 `git commit -- <paths>`。
- **生产动作一律受管 Python**（禁 cmd/PowerShell 落地）：`C:\Users\Administrator\.workbuddy\binaries\python\versions\3.14.3\python.exe`。

## 1 部署 / 发版
- 生产真源 `C:\Program Files\Stelarith\`；换生产=换 exe+qml 整目录（SOP：停任务→杀进程→备份→拷件→sha256→Start）。杀进程前 ctypes 取真实 exe 路径防误杀开发实例。
- 换 qml 前必验「import 模块目录非空」+「Qt6*.dll 可达」；用旧完整树打底+新 QML 覆盖。`_deploy_agent.py` 的 `QML_FILES` 是白名单（忘登记=静默缺文件；`scripts/_*.py` 在 gitignore 换机即丢）。
- ⚠️ 生产长期落后工作区（10-31 实证 exe 停 10-28）；部署前 dry-run 比对两侧 qml 项数。部署脚本别重跑 `--go`。
- 云端=工作区份 `Stelarith-cloud/`；版本真源 ota.json；改代码必须重启 `_restart_cloud.py`；ota*.json/assets/pkg 均 gitignore。
- **11-26 双云端并存（切换中）**：新机 `147.139.166.233`=`server.245959623.xyz`（阿里云轻量 1C1G Ubuntu22.04；Node22+systemd+nginx 80/443→8788+swap1G；health/WS101/register/api.devices 实测全通，OTA url 仍指 control）；旧链路 `control.245959623.xyz` 走 CF 隧道回本机 8788（两实例 uptime 各自独立）。**切换只差 DNS**：端侧地址在数据目录 `agent.env`（`STE_QT_WS_URL`，非硬编码），viewer 默认 `wss://control.245959623.xyz/ws/viewer`（viewerbackend.cpp:87），站点 `.env` 有 `PUBLIC_CLOUD_WS_URL`；故把 control 解析改到新机即全网生效、端侧零改动。**卡点**：CF 凭据权限不足（`cf_api` Bearer 对 tunnel/zone 401/403），DNS 需可用 token 或 CF 面板手改。**未同步**：本机 ota 有 0.6.76 beta（11-26 08:53），新机仍 0.6.75；业务库全在本机（`device-ledger` 11 台 / `class-dir` 18 班 / `class-room` 226 事件+13 课表 / `instruction-queue` 52 条 / `interact` 空），新机 devices 曾仅探测 1 台；**11-26 22:44 已把 5 库+3 ota 迁到新机**（校验：devices 11 / classes 18 / class_events 226 / class_timetable 13，OTA 升到 0.6.76），旧机库保留为回滚源；快照 `Stelarith-cloud/backups/db-snapshot-202611261443`。**11-26 23:00 已切 DNS 完成**：`control` → A `147.139.166.233`（橙云 + CF Origin 证书，SAN 含 `*.245959623.xyz`，2041 到期）；四项验证全绿：health 返回新机 uptime、`/api/devices` count 11、OTA 0.6.76、`/ws/agent` 与 `/ws/viewer` 均 101。旧机 8788 + cloudflared 隧道仍在线作回滚（未停）。11 台台账当前全 offline（多为历史测试设备，最新 lastSeen 11-26 13:51），**尚无真实教室机连上**。SSH：`root@147.139.166.233` + `D:\Download\aliyun001.pem`（pem 登录 OK，口令被拒）。
- **11-27 雅加达节点实测（纠正地域）**：机房实为**阿里云印尼雅加达**（`ipinfo` city=Jakarta，AS45102），**不是香港**；本机→该机 RTT **366 ms**。运营三修已落地：`data/events.log` 开始落盘、闪传令牌已配（UDP 8789 / TCP 8790 监听）、OTA 包 0.6.75+0.6.76+viewer0.6.67 已上传（sha256 与清单一致、公网 200、`OTA 资产自检通过`）。压测结论：视频 `h264-data` 经 CF **130–140 KB/s**、首帧 1.3–2.2s，15fps×80KB 只到 28/45 帧；云端回环对照 1 MB/s/0 丢帧、服务器出口 137 MB/s ⇒ **瓶颈是跨境链路不是代码**。闪传=服务端就绪、**端侧零实现**（全仓无 `tcp-session`/`udp-session`），且云端下发 `tcp.host=0.0.0.0`、安全组未放 8790/8789。WebRTC 信令 offer/answer/ice 双向全通。
- **11-27 真机首接上线 + 降档真机生效**：本机 `N7-20091211` 直跑 `Stelarith-control-qt\build\stelarith-agent-qt.exe`（**0.6.77 工作区构建**，非发布包）已连新云端，`/api/devices` 显示 online / framesIn / heartbeatsIn 正常，viewer 订阅可收到真实画面。**配置真源 = `%LOCALAPPDATA%\xingjikong\agent.env`**（`agentEnvPath()`，main.cpp:3154），`C:\Program Files\Stelarith\agent.env` 仅兜底 —— 改错文件三行静默失效（踩过：仍 854×480/1s）。真机降档实测 **480×270 / 14.3 KB/帧 / 2.0 s / 均速 7 KB/s**。正式 Inno 安装包在本机被安全软件拦：`Temp\is-*.tmp` 创建报「错误 5 拒绝访问」，Program Files 装不进 → 改用 build 产物直跑；直跑实例**不写** `agent-qt.log`（该文件仍 0 字节，别拿日志当唯一判据，以云端帧尺寸为准）。
- **11-27 本机策略：工作目录内不许直接跑 exe，只能放下载目录**。被控端已部署到 `D:\Download\stelarith-agent\`（240→264 MB，含 Qt 插件与 `resources\icudtl.dat`+`v8_context_snapshot.bin`），从该目录启动可正常上线（online、8 条 TCP）。**踩坑**：`robocopy src dst 多个目录名 /E` 只会建**空壳目录**（`platforms` 等 0 文件），表现是弹「no Qt platform plugin could be initialized」并 0 MB 静默停在弹框、云端 offline、日志不写 —— 必须**逐目录单独 robocopy**。一次性固化：`scripts\deploy-agent-to-dir.ps1`（逐项复制 + 自检 qwindows.dll/icudtl.dat/qml\QtQuick）。
- **11-27 计划任务 `StelarithAgentQt` 已改为下载目录部署 + 自愈**：动作 `D:\Download\stelarith-agent\stelarith-agent-qt.exe`（WorkingDirectory 同目录），Principal=当前用户 InteractiveToken + HighestAvailable；触发器 = LogonTrigger（登录即起）+ **TimeTrigger 每 1 分钟**（配合 `MultipleInstancesPolicy=IgnoreNew` 实现"在跑就忽略、没了就起"）；`ExecutionTimeLimit=PT0S`、`RestartOnFailure 3 次/1 分钟`。**坑**：只给 LogonTrigger 挂 `Repetition` 不生效（实测强杀后 80s 未拉起），必须另加 TimeTrigger。实测强杀 75s 内自愈并重回 online。XML 需 UTF-16 才能 `schtasks /Create /XML`。
- **11-27 真机指令链路验收 + 一个噪声源**：`POST /api/instructions {uid:N7-20091211, action:notify}` 返回 `state:sent`，随后事件出现「设备真实执行回执 action=notify result=done」、`pending` 为空 ⇒ 云端→真机指令闭环成立。同时发现 **`events.log` 10861 行里有 4568 条 `BAD_TOKEN`（42%）**，来自两台 0.6.75 老机 `DESKTOP-I15OM55` / `我是刚子我牛逼`（`connectedAt` 空、从未成功注册、lastSeen 约 2 天前）：DNS 切到新机后它们仍带旧令牌每几秒重连，已多次触发「握手风暴限流」。云端取 IP 只用 `req.socket.remoteAddress`（不读 XFF），nginx 只传 `X-Real-IP`，所以事件里 ip 全是 127.0.0.1，定位来源需 nginx 加 `real_ip_header CF-Connecting-IP`。
- **11-27 令牌统一 + nginx 真实 IP（修掉迁移遗留）**：新机 `.env` 的 `CLOUD_WS_TOKEN` 原本是 **17 字符占位 `013456…`**，与旧机 **20 字符 `012345…`** 不一致 ⇒ 迁移后所有带静态令牌的 0.6.75 老机全 BAD_TOKEN。已把新机改回旧值（备份 `…/.env.bak-20261127-105301`），重启后 **`2026_xlzx_208`（班级机 0.6.75）当场恢复 online** 并正常上报 frame_push/ota_health；`N7-20091211` 走设备票不受影响。仍失败的两台 `DESKTOP-I15OM55` / `我是刚子我牛逼` 带的是最早内置默认令牌（`dev-cloud-token`），必须机器侧改 `STE_QT_WS_TOKEN`（脚本 `scripts\repair-agent-token.ps1 -Token <值>`）。**nginx 已加 CF `real_ip_header CF-Connecting-IP` + 22 个 CF 网段**，事件/访问日志才能看到真实来源；实测噪声来源 = `113.138.112.109` + `240e:359:…`（陕西电信，即用户自己网络）。⚠️ nginx 站点备份**不能**放 `sites-enabled/`（会被 include 成第二个 default server，`nginx -t` 报 duplicate），本次已移到 `/etc/nginx/backups/`。
- viewer 发版：手改两副本（CMakeLists+main.cpp；`bump-version.mjs` 单品升版不能用）→ `_build_viewer.py` → makensis → `publish-release.mjs publish --product viewer`（stable 与 rc 各一次）。
- 443/wss：`control.245959623.xyz` 回源 8788；GitHub curl 加 `--ssl-no-revoke`。
- **11-26 CIMS 已物理删除**：`D:\Stelarith\Stelarith-cims-eval`（2.66GB / 67194 文件）+ `_probe-cims` + 计划任务 `CIMS-Backend-AutoStart`/`CIMS-Backend-Guard` + portproxy `::1:8096`；目录/任务/进程/监听均归零。站点 `src/lib/server/cims-*.ts` 仍在调 8096/8097，找不到后端会超时（属预期，源码未改）。

## 2 编译 / 自检
- Qt 6.12.0 `D:/QTqwq/6.12.0/msvc2022_64`；正解=跑 `_build_agent.py`/`_build_viewer.py`（shared 必带否则 C1083）；MSVC 在 VS 18 BuildTools；cmd 被禁 vcvarsall 走不通。
- qml.exe GUI 子系统 console.log 不进 stderr ⇒ 需 `QT_QPA_PLATFORM_PLUGIN_PATH` + `QT_ASSUME_STDERR_HAS_CONSOLE=1`；offscreen 截图必须 `QT_QPA_FONTDIR=C:\Windows\Fonts` 且等动画落定。

## 3 仓库 / UI / 门禁
- github `WuMengAA/xingjikong-qt`；根仓即 meta。UI 库=根 `ui/qtshadcn`（QtShadcn，shadcn/ui 体系，`import QtShadcn`）+ 令牌 `shared-qml/ui/theme/Theme.qml` + 包装层 `ui/App*.qml`(16 件)；Md3/ash 均已退役，两端 md3 组件层已归零。**本项目不是 MD3。**
- `Theme.neutralAccent`：一处开关全部选中态变中性反白（被控端「不要紫色」）；**OOBE 是独立文档须在 OobeWizard.qml 再设**。
- ⚠️ 10-29 用户裁决：两端全量 QtShadcn（vendor 已迁至根 `ui/qtshadcn`，旧 `third_party/qtshadcn` 已删）。**`QT_QUICK_CONTROLS_STYLE=Basic` 必做**（两端 main.cpp qputenv）；QtShadcn 是 static 模块 ⇒ 裸 qml.exe 报 plugin not found；Theme.qml 自带调色板不 import 它。
- 门禁 **15 件**在 `shared-qml/scripts/`：file-size（台账 `fixtures/oversize-legacy.json`，2026-11-25 重建 59 项、每条一行动作；**只手工改 lines+next，禁 --update-whitelist 洗白**）/ ui-terms（禁用词：教室机·机器·电脑·节点·黑屏·投屏·学生机 ⇒ 一律「设备/X端」）/ ui-contract / qml-structural / module-registry / action-manifest / change-contract 等。**2026-11-25 全量 15 件已全绿**；change-contract 基线已推进到当日四仓 HEAD，历史 278 个薄提交不再回溯，新提交必须四段。
- **工程卫生/协作现行版**：`ai-docs/工程治理与协作风格-2026-11-25.md`（根目录只放 4 类文件；台账只许变短；对话结论先行+证据；旧史进 `ai-docs/archive/`）。`PROJECT_MAP.md` 2026-11-25 已重写为现行入口图，旧扫描稿在 archive。
- 被控端页=`qml/shell/AgentPages.js` 声明表；AGENTS.md §9=UI 红线、§10=工程红线；**§7 第三条（11-01）：开工前 `wbds.mjs kickoff xingjikong` 查跨线便签**（工作台 `D:\DeepSeekHarness\workbuddy-deepseek-workbench`，只是便签墙不是闸；WorkBuddy 侧无 wbds_* 工具只能走 CLI）。

## 4 现役能力（判断实现 ⇒ grep blob，不信提交信息/文档）
- 设备身份两维 `(归属码, role∈{classroom,broadcast})`；班级归属只认 knownDevices；班级接入码 6 位票 → `/api/device/activate`。
- 课表：72 ClassPlan=12 群×6 天；排序=AssociatedGroup 首现顺序；TimeType 0=上课/1=课间/3=行动。
- 云端班级域 class-events/room/data/admin/timetable.js；viewer 班级域 `src/class/`；发布中心 `POST /api/class/publish`。
- **灵动岛顶替 ClassIsland（11-01 三步全完，全未部署生产）**：①EndTime 绝对结束时刻（setEndTimeForNext，d2e8ca6）；②通知提供方注册制 8 提供方×渠道（`src/notify/provider_registry.*`，未知名放行，门控已全接线含新增 notifyExamMode，d4330cf/239e3db）；③排队仲裁——低优先入队（队列 4）不顶当前、enterIdle 出口补播（e599103）。**抢占在播未做**。探针：--endat/--providers/--queue 均带反向对照。ClassIsland 是 GPL-3.0：只学机制不移植不复制。

## 4.5 盘点纪律（10-31）
- 文档/旧记录的"未完成"可能是过时误判（10-31 连抓两处）；"API 已就位"要验真存在 ⇒ **动手前先 grep 核验**。

## 5 踩坑实证（精选高复发）
- QML 类型静默抢占：显式 import 优先级高于隐式 ⇒ 同名包装件永不被用；包装件与自身同名=自引用。
- x/y 恒相对父坐标；底色看"父是谁"（页面上用 surface，面板上用 surfaceVariant）。
- **QML 静态检查全不可信**：两个 Component.onCompleted=整页不加载；删 wrapper 漏补根级 `}`=整页静默空白（只能 qml.exe 直接加载诊断）；唯一可信出口=真 exe/探针运行时。
- `.pragma library` 必须在前 128 字节（中文注释会超）；copy_directory 只复制不删旧件；configure 期 QML 扫描滞后一个周期。
- LNK1104=exe 被占用（并行线在 build/ 起的实例**不杀**）；taskkill //PID。
- 跨子目录引兄弟组件必须 `import "../"`；跨 TU const 默认内部链接须 `extern const`；**搬家后去 inline**（单 TU 定义不产外部符号⇒LNK2019）；纯搬迁不动对齐。
- 布局红线：班级工作台三栏最小 1220 宽；「按钮按不动」=在可视区外。
- 日志：被控端 `%LOCALAPPDATA%\xingjikong\agent-qt.log`；抓图只用 `_shotpw.py`（BitBlt 全黑）；临时 QSettings 写入不落地须显式 sync；本会话注册表可能 AccessError（探针切 ini）。
- git stash/pop 在 autocrlf 下静默改行尾；`.nsi` 会丢 UTF-8 BOM。

## 6 落点
- **被控端优先、岛为主入口**（老师面对讲台机）：老师当场用的能力主入口一律放被控端/岛；管理端面板是陪跑。

## 7 顶层指导
- QML 纯图形禁逻辑；远程桌面=DXGI+FFmpeg H264+WS 透传（待建）；Local API 127.0.0.1:8080（待建）；多租户 class_id（待建）。
- UI 规范（10-29）：去边框；圆角 Theme.radius.lg；颜色一律 Theme.color.* 禁硬编码 Hex；禁裸 Button/TextField 必须(AppButton|AppInput)；只用 Layout；单文件 ≤300 行。
- main 拆分已完成（9026→**4399**，2026-11-25 门禁实测）：只保留「只降不升」护栏（check-main-size.mjs）；新业务进 `src/<domain>/`；跨 TU 依赖注入 `g_xxxDeps` 模式。

## 8 viewer 打包与外壳（11-01 并行线实证）
- 打包三坑：`file(GLOB)` 须 CONFIGURE_DEPENDS；NSIS SetOverwrite 默认 off（升级装 rc=0 但 exe 旧）+ 跨 Session 杀不掉 ⇒ Rename 让路；.nsi 丢 BOM。
- QtShadcnplugin 曾无人依赖从未构建（viewer 打不开根因）；修=add_dependencies+整目录同步。
- 外壳：10-29 只迁 9 个页面、外壳从未迁移；11-01 并行线已转正新外壳（退役 5 经典件、删预览闸、rc.10 已发 OTA）；**viewer 已发版，被控端仍落后多个提交（U盘/EndTime/提供方/接线/排队，未部署）**。
- 命名纪律：`backend`=全局 context property 可直用；`backendRef`=转发名，子件自行声明同名会 Binding loop 全 undefined。
- 遗留待办：用户曾点「切 QtShadcn 主题」指 viewer 外观层选错（App* 自绘层 vs QtShadcn 原生件），**被用户叫停未做完**；广播站地址更新（voicehub-2026.netlify.app）任务未开始即被打断。

## 9 校区与班级组织驱动器（11-27 新建）
- 新文件：`Stelarith-cloud/src/org-store.js`（org.db 三表 campuses / campus_classes / campus_members）+ `src/org-api.js`（`/api/org/*`，走 isViewerApi 鉴权组；写权限限 platform_admin / schoolAdmin / classOwner）。
- 三条硬规则只在 store 一处实现：① 一班只归一校区（主键 `(tenant_id, class_code)`，换校区必须走 `moveClass`）；② 同校区 `(年级,班号)` 唯一（partial unique index，空值不参与）；③ 容量闸（capacity=0 为不限）。
- 设备 uid → 组织：`parseDeviceUid()` 按命名规范 §9 解析（出厂主机名/昵称/单字母直接拒），`resolveDeviceOrg()` 先按校简称找候选校区、同校简称多校区时**要求 uid 带校区段**（不猜），再按 (年级,班号) 反查班级码。
- 已接入：index.js 启动 init（排在 initTenants 之后）+ 鉴权组 + 分发；备份集加 org.db ⇒ `BACKUP_ITEMS` 变 7 项 / 5 库，`backup.mjs` 的 `CONFIG_FILES` 与 import 同步。
- 验证证据：`tests/unit-org-store.mjs` **20 用例全绿**；`tests/unit-class-catalog.mjs` **65/0**（改真源后已跑 sync-class-doc.py）；隔离实例（127.0.0.1:18788 + 临时库）实测 `/api/org/campuses`、`campus/upsert`、`class/attach`、`resolve`、无令牌 401、`/api/classes` 未被吞，全通。
- **11-27 下午补齐两项（用户「下一步全选」）**：
  - ① 注册期 uid 校验已接：`config.js` 新增 `ORG_UID_ENFORCE`（`off|warn|enforce`，**默认 warn**）；warn 记 `pushEvent('warn', '设备 uid 不符合命名规范（命名与版本约定 §9）', {uid,reason,mode})` 但照常注册，enforce 才 `BAD_UID` + 断开。默认 warn 的理由：存量十几台 `DESKTOP-*` / `u1` / `probe_*` 不能因规范先被踢下线。
  - ② `/api/org/campuses` 并设备在线数：每校区 `deviceCount/onlineCount`、每班 `devices[]/onlineCount`，并有顶层 `unassigned`（有 classCode 但没挂校区的对账栏）。依赖注入 `listDevices`，不 import registry。
  - **已部署生产**（147.139.166.233，`stelarith-cloud`）：6 文件上线，备份 `.bak-org-20261127-154811`；PASS 实测 `xianlin` 校区 capacity 12，台账回填两班（2028/08、2028/09）⇒ classCount 2 / deviceCount 6 / remaining 10，未归属仅 `cls-fbe3c89dc4`(N7)；warn 实证 `uid=2026_xlzx_208` 记警告仍推帧。
  - **未验证**：enforce 模式（默认 warn，切换需另行点单+重启）。**事故已闭环**：隔离验证曾漏设 `CLOUD_DEVICE_LEDGER_DB_FILE` 写到生产台账（假行 DESKTOP-ISO0001 + 一台版本号被刷），已按 11-26 快照逐字段回滚，备份 `device-ledger.db.bak-iso-20261127-145611`。
- ③ 历史班级码 `xlzx_2028_08` / `cls-<10hex>` 属 class-dir 体系，与 §9 的 uid 规范是两套键，并存不冲突，别混改。

## 10 遗留令牌救援闸（11-27，默认关闭）

- 起因：两条老机（`DESKTOP-I15OM55`、`我是刚子我牛逼`）agent.env 写死内置 `dev-cloud-token`，约 39 条/分钟 BAD_TOKEN。纯线上救不了：OTA 要在线才推（死锁），`config_push` 白名单只认 `feature/ui/play`（`src/config/config_push.h:50-57`），推不了 `STE_QT_WS_TOKEN`；端侧能远程改令牌的唯一入口是「远程终端」，而它在机器旁没人点头时会拒绝（`main.cpp:2530-2540`）。
- 做法：`src/rescue-alias.js` 纯判定 + `config.js` 两键 `CLOUD_WS_TOKEN_ALIASES` / `CLOUD_WS_TOKEN_ALIAS_UIDS`（默认空 = 闸关死），`index.js` register 在 `safeEqual(token, DEV_TOKEN)` 不通过时才有这一段：uid 与令牌**双白名单**精确命中才放行，并 `pushEvent('warn','设备使用遗留令牌登录（救援白名单）')` 留痕；启动时若开了闸打 `console.warn`。
- 纪律：旧令牌是公开值 ⇒ uid 白名单只放"确实要救的那几台"，**不许整校通配**；宁可留空也不要留一个长期开着的闸。
- 验证：`tests/unit-rescue-alias.mjs` **11/0**；`npm run test:unit` 23 套 EXIT=0；服务器隔离实例（18789 + 临时库）三例实测：白名单 uid+旧令牌→registered+watch、非白名单 uid→BAD_TOKEN、白名单 uid+错令牌→BAD_TOKEN，事件 warn 1 / error 2。生产已部署（备份 `.bak-rescue-20261127-155629`，PID 161767），未配 env 时行为与改造前一致。
- 未做：**尚未对真实两台开闸**（安全边界变更需用户拍板）；真修复仍是到机器跑 `scripts\repair-agent-token.ps1 -Token <20字符>`。

## 11 N7 = 本机开发环境（用户 11-27 明确约束）

- **N7-20091211 是本机，属开发环境，不允许任何外部访问操作**：不挂任何校区、不接受云端远程终端/指令操作。
- 已做：2026-11-27 17:06 把 `N7-20091211` 写进云端测试白名单（`test-whitelist.json`，HTTP 实测 `env=test`）。它的班级码 `cls-fbe3c89dc4` 是人工建的「测试班」，**保持 unassigned，不要挂进 `xianlin`**（会污染真实班级统计与容量）。
- 环境核实（只读）：本机对外监听只有系统 135/139 与浏览器本地端口，`stelarith-agent-qt` 只做**出站**连接；外部无法主动连入 N7。
- 若以后要彻底断开云端操作面：停 `StelarithAgentQt` 计划任务即可（需用户点单，且会影响用生产云端做开发验证）。

## 12 管理端 Web 组织页（11-27 上线）

- 新增 `Stelarith-cloud/src/org.html`（319 行，单文件零依赖）+ `index.js` 的 `/org` 路由 + `admin.html` 顶栏「组织管理」入口。公网实测：`https://control.245959623.xyz/org` → 200，`/admin` → 200。
- 能力：校区卡片（名称/校简称/容量进度条/设备数/在线数）、班级行（年级-班号、设备 chips 在线绿点、移动/摘除）、未归属班级对账栏（一键挂到校区、填年级班号）、新建/修改校区。鉴权复用管理台 `admin_token`。
- 边界裁决写进 `AGENTS.md` §12：浏览器 = 管理端（`/admin`+`/org`），Qt viewer 只做画面墙不碰组织管理，被控端永不做管理界面。
- 未验证：手机真机点击（只验到公网 200 与内嵌 JS 语法）；未做设备详情页与实时画面。
