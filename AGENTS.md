# 星集控 · AI 分工与协作约定（AGENTS.md）

> 生效：**2026-10-05** ｜ 适用：**所有在本目录工作的 AI 会话**（WorkBuddy / DeepSeek Harness / 未来任何 agent）
> 读取时机：**开工前先读本文件**；收工前回写第 6 节「当前指针」。

> **项目是什么（初心，别忘）**：星集控 = 面向学校管理者的一体化集控开源平台（全栈 MIT）。
> 教室一体机上的被控端默默执行（锁屏/关机/截图/通知/远控/课表），老师电脑上的管理端看得见、点得到，手机端只做精简应急，网页只做 API 出口与 OTA 兜底。
> 数据模型按「多学校 × 多班级」预留；课表按班级，作息全校共用；角色默认班主任 / 学校管理员 / 电教委员 / 老师。
> CIMS 是已废弃的旧项目、原版无集控功能，**不是对标目标**。
> 全部历史文档已归档为 `ai-docs\archive\docs-all-2026-12-05.zip`（193 个文件），需要查旧设计从压缩包里翻，不要再往 `ai-docs\docs` 里堆新流水。

---

## 0. 一句话

**一条线一个 AI，物理隔离优先；不得不同目录时，靠本文档 + git 交接 —— 两个 agent 同时改同一个文件 = 事故。**

（2026-10-05 就发生过一次：两个会话同时改 `Stelarith-control-qt\src\main.cpp`，靠 git merge 才收的场。）

### 📛 main.cpp 禁令（机制强制，不是商量）

`Stelarith-control-qt\src\main.cpp` 曾 9026 行、74 个全局、113 个 static 函数，
业务和装配搅在一起，策略层没法单测（用户原话：「你也没有真正前后端分离」）。

**五条，违反就退回重做：**

1. **只做装配**：全局定义、对象构造、信号接线、进程生命周期。
   业务判断一律进 `src/<domain>/`（`src/noise/`、`src/tts/`、`src/ota/`、`src/policy/` 都是现成例子）。
2. **行数只降不升**：`node Stelarith-control-qt/scripts/check-main-size.mjs` 比台账，多一行就 exit 1。
   拆完跑 `--update` 下调；**禁止上调台账**。
3. **一刀一轮，拆干净**：认定一个簇，就整块搬走、当轮拆完、当轮提交。
   不许"先加一点下次再拆"，也不许把一个簇切成十几刀慢慢磨——那是拖延，不是拆分。
4. **提交前必跑门禁**：`.git/hooks/pre-commit` 会拦。动了 main.cpp 就强制校验，不过就拒。
   `--no-verify` 跳过视为违规。
5. **分层**：域只算数；域服务只定策略；应用服务抓帧/序列化；只有传输与装配层知道 WS。
   `connect(域信号, ws, []{ sendEvent(...) })` 视为违规。

> 现状：2026-11-25 门禁实测 **4399 行**（峰值 9026，降 51.3%），新代码只进 16 个域模块。
> 行数只降不升：`node Stelarith-control-qt/scripts/check-main-size.mjs` 比台账，多一行就 exit 1。

---

### 0.1 机器职责（2026-12-15 用户定）

| 机器 | 状态 | 用途 |
|---|---|---|
| 本机 Windows（N7-20091211） | **常年 7×24 不关机**（CPU 故障是已知风险，用户接受） | 唯一主开发/生产机；站点 8090、云端 8788、定时任务、发版都在这台。允许随时重启站点与服务 |
| Ubuntu 192.168.1.200 | **备用机，用户经常关机** | 只作离线兜底/试验；**任何自动化、定时任务、依赖常驻的验证都不要押在它身上** |

> 后果：需要"一直开着才有意义"的东西（cron、自检、OTA 分发、站点）一律落本机，不得要求 Ubuntu 在线。

**"官网"到底指哪个（2026-12-16 用户纠正「什么8090啊，vue」）——别再搞错：**

| 说法 | 真实工程 | 入口 | 边界 |
|---|---|---|---|
| **星集控网页端（用户口中的"官网"）** | `D:\Stelarith\Stelarith-portal\web`（**Vue 3 + Vite**，`base=/app/`，hash 路由） | `#/home`、`#/campus`、`#/docs`… | 文档、门户、手机视图都在这里。改完 `npm run build` 输出到 `../public/app`（`Stelarith-portal/public/app`） |
| 站点线 | `D:\Stelarith\Stelarith-website\stelarith`（SvelteKit，8090） | 本机 `127.0.0.1:8090` | 博客/文档站，**不是**用户说的官网；给它写的内容不会出现在 Vue 门户里 |

- 给"官网"加内容 = 改 Vue 门户；给 SvelteKit 站点加内容 = 另一件事，两者内容不互通。
- Vue 端没有 router 依赖，路由靠 `App.vue` 的 `parseHash()`；新页面 = 在 `web/src/views/` 加 `<Name>.vue` + `App.vue` 里挂一条 `v-else-if`，需要公开访问就加进 `parseHash` 的免登录白名单。
- 文档页现状（2026-12-16）：`web/public/docs/*.md` + `index.json`（7 篇，源自 `Stelarith-website/stelarith/content/docs`），渲染器 `web/src/lib/markdown.js`（零依赖），页面 `web/src/views/Docs.vue`，路由 `#/docs?doc=<slug>`。文档**不要手改门店副本**：跑 `node scripts/sync-docs.mjs`（`--check` 只比对，不一致 exit 1），源仍是站点线 `content/docs/08~14`。

**门户常驻（2026-12-16 落地，`127.0.0.1:8101`）**——门户不是"构建完就完"，它是本机常驻服务：

| 件 | 值 |
|---|---|
| 计划任务 | `StelarithPortal`（SYSTEM / HIGHEST，**开机 + 每 5 分钟**双触发器，`-Force` 覆盖注册） |
| 启动器 | `Stelarith-portal\run-portal.cmd`：端口守卫（已监听就退出，绝不动健康实例）+ 崩溃 10s 重启 |
| 日志 | `portal-launcher.log`（触发/重启）、`portal.out.log`（服务 stdout） |
| 安装脚本 | `Stelarith-portal\scripts\install-portal-task.ps1`（提权跑：注册 → 清非托管实例 → 起任务 → 验 200 + 15s pid 稳定） |
| 验收 | `/app/` 200（SPA 入口 + assets）、`/app/docs/index.json` 200 且七篇逐个 200 |

- **`.cmd` 必须纯 ASCII + CRLF**：cmd 按 OEM 码页解码，UTF-8 中文注释 + LF 实测整段解析失败、一个日志都没写出来，任务注册成功但 8101 一直空着。
- 门户仓 `D:\Stelarith\Stelarith-portal` 目前**无 remote**（旧 Gitea 随 VPS 消失；`GitHub-270315` 那把细粒度 PAT 无权建仓，`POST /user/repos` 返回 403）。备份缺口，待用户建好仓库再 `git remote add`。

**公网 `www.245959623.xyz` 与 VPS 147.139.166.233 不属本项目**（2026-12-16 用户原话「www 永远和你没关系」「VPS 快到期了」）。
内容、构建、验证全在本机做，不要再往那台 VPS 部署、也不要再拿公网页面当验收标准。
由此带来的两点硬事实：
- Website 仓的 `origin` 是 `gh.245959623.xyz`（自建 Gitea，随 VPS 过期一起消失），**不算备份**；代码真源是本地 + GitHub `WuMengAA/Website`。
- 任何"公网可访问性"都不再作为完成判据；判据只有本机构建通过 + 本机服务 HTTP 200 + 内容命中。

---

## 1. 分工表（谁管哪条线）

| 线 | 工程 / 目录 | 归属 | 边界 |
|---|---|---|---|
| **Qt 线** | `Stelarith-xingjikong-qt\{Stelarith-cloud, Stelarith-control-qt, Stelarith-viewer-qt}` | **DeepSeek Harness**（2026-10-06 00:33 接手；此前 WorkBuddy） | 云端中转 8788 + 教室机被控端 + 老师机管理端 |
| **站点线** | `D:\Stelarith\Stelarith-website\stelarith`（8090） | **DeepSeek Harness** | 网页 / 集控面板 / 账号 / 站点 API |
| CIMS 线 | （**已退役**） | **无人** | 不要动 8096/8097/8098；隧道里指向 8096 的规则已删 |
| 其它工程 | Music / voicehub / canteen / esp32 / cims-eval … | **都不属于本项目** | **谁都不许碰**（改别人工程=最严重违规） |

> **2026-10-06 00:33 分工变更（用户裁决）**：Qt 线从 WorkBuddy 转到 DeepSeek Harness ——
> 「你做被控端得了」。转手依据：`D:\Stelarith\Stelarith-xingjikong-qt\.workbuddy\memory\2026-10-05.md`
> （1042 行工作日志，最后段落 = 全屏通知三改 / 单实例守卫 / 静态区停重绘）。
> WorkBuddy 最后一次提交：standalone 仓 `0f0b066`（0.6.0 版本收敛，2026-10-06 00:14）。

> **2026-10-28 23:xx 双轨并行约定（用户裁决，修正"接管=WorkBuddy 退役"的理解）**：
> WorkBuddy **不退役、可能继续使用**；双方**统一在 DeepSeek Harness（DSH）工作区与环境要求下并行工作**。
> ① **工作区唯一** = `D:\Stelarith\Stelarith-xingjikong-qt`，双方都在此仓库工作；
> ② **环境要求对双方一致**：受管 Python（生产动作）、禁 cmd/PowerShell 落地、门禁九件、提交路径限定（永不 `-A`）、加减归档全账、QML 纯净封杀令；
> ③ **记忆/skill 已接入 DSH**：16 个星集控 skill 复制至 `C:\Users\Administrator\.dsh\skills\`（catalog 已生效），DSH 核心记忆已接管用户/环境/项目三节；WorkBuddy 源 `C:\Users\Administrator\.workbuddy\` **保留只读，未移动未删除**；
> ④ **记忆唯一出处仍为** 项目 `.workbuddy\memory\MEMORY.md` + 每日 daily log（双方共用，防双轨漂移）；
> ⑤ **并行防撞车**：任何一方开工前按 §7 自检（`git status --short` + 近 15 分钟 mtime），发现对方在动 → 停手登记，不覆盖、不"改完再合并"。
> 依据：用户原话「有可能还会使用 work Buddy 所以统一在 deepseek 工作区和环境要求下并行工作」。

> 判断"这算不算我的线"：**看工程目录属不属于上表**。不确定 → 先问，别动手。

---

## 2. 铁律（违反即事故）

1. **只改自己线内的工程**。跨线改动**必须先登记**（写进本文件或对话），得到确认再动。
2. **同一文件禁止两人同时开**。开工前先 `git status --short` + 看文件 mtime；
   **发现对方刚动过 → 立刻停手**，不要"我改完你再合并"。
3. **不删非本次自建的文件**；批量删前先备份 + 逐条列出清单 + 等人确认。
4. **官网 8090 该重启就重启**（2026-12-15 用户授权，原话「该重启就重启」「重启了更好」）。
   改完内容或代码不要攒着等"下次一起"，直接重启：`Stelarith-website/stelarith/scripts/restart-site.ps1`
   （加 `-Rebuild` 会先 `npm run build` 再拉起，脚本自带等 HTTP 200 + /docs 列表自检）。
   ⚠️ 8090 那个 node 属主不是本会话令牌：普通会话 `Stop-Process` / `taskkill` 一律 `Access is denied`，
   靠 `Start-Process pwsh -Verb RunAs` 提权才能杀（2026-12-15 实测可行，UAC 会自动通过）。
   **`run-prod.bat` 是自循环监督者**，两个副本会互相 `taskkill` 对方的 node，症状是 8090 的 pid 每几秒变一次、
   `stelarith-launcher.log` 里刷 `node exited RC=1`。出现这种抖动不要继续拉新实例，改用
   `scripts/site-reset-once.ps1`（提权跑：全清 launcher+node → 只起一个 → 验 /docs 列表 → 观察 20s pid 稳定）。
   脚本报错不等于站点坏了，先 `curl` 一下 8090 再判断。
   **开机自启已补齐（2026-12-15）**：计划任务 `StelarithServer`（SYSTEM / HIGHEST，开机 + 每 5 分钟双触发器，
   动作 `cmd /c run-prod.bat`），安装脚本 `Stelarith-website/stelarith/scripts/install-site-task.ps1`。
   查它：`Get-ScheduledTask -TaskName StelarithServer`、`Get-ScheduledTaskInfo -TaskName StelarithServer`。
   ⚠️ 不能再先 `Unregister` 再 `Register`（删除异步，会把紧接着的注册吞掉，任务凭空消失），只用 `-Force` 覆盖。
   云端(8788) 与在线被控端（`C:\Program Files\Stelarith\`）仍按老口径：
   要验证就**另起隔离实例**（假 uid，指本地）或用隔离端口/DB，验完只杀自己那个。
5. **每批次收工**：`git commit`（写清改了什么/为什么/验证了什么/**没验证什么**）+ 更新状态记录。

---

## 3. 交接机制

- **git 是唯一交接面**。commit message 必须含：改动清单、行为差异、验证证据（命令+数字）、**未验证项**。
- **状态记录**：历史文档已整体打包为 `ai-docs\archive\docs-all-2026-12-05.zip`（含旧的逐次流水与设计稿），只作留档、不再日常引用。
  当前状态以 `git log -5 --format='%h %ad %s'` + `.workbuddy\memory\MEMORY.md` 及每日 daily log 为准：开工先看近期提交，收工写进 commit message。
- **根仓库结构**：`D:\Stelarith\Stelarith-xingjikong-qt` 是 git 仓库，三个子工程是 **gitlink**。
  **各线只提交自己那个子仓**，别去动根仓库里别人的 gitlink。

---

## 4. 共享触达点（改这些之前必须打招呼）

| 共享物 | 现状 | 规则 |
|---|---|---|
| **Cloudflare 隧道 ingress**（决定谁上公网） | 隧道 `9d95ef14-…`，zone `245959623.xyz` | **改前先报**。⚠️ 顺序敏感：**新路由必须排在通配规则之前**，否则被静默吞掉。脚本：`Stelarith-xingjikong-qt\scripts\add-cloud-ingress.ps1`（幂等，支持 `-WhatIfOnly` / `-DropHostname`） |
| **命名规范** | 已定 | 被控端 `class_<校简称>_<届>_<班号>`（例 `class_xlzx_2028_08`）；管理端 `admin_xlzx_2028_08`；每台唯一、全小写 |
| 云端令牌 | Qt 线持有 | 改一处**必须成对**改客户端（见 `ai-docs\配置与凭据清单.md`） |
| `D:\Stelarith\_deploy\` | 旧线包已清 | 新产物只认 `Stelarith-control-qt\dist\stelarith-agent-setup.exe` |

### 4.1 设备命名（唯一出处不在此处）

**设备 uid / 显示名的唯一出处**：`ai-docs\命名与版本约定.md` §九（2026-11-27 立）。
本节只留三条硬约束，细则一律以 §九 为准，不在此复制：

1. **uid 唯一、全小写**，结构 `<role>_<school>[_<campus>]_<cohort>[_<class>][_<seat>]`，`role ∈ {class, admin, test}`。
2. **不用出厂主机名、昵称、单字母、无前缀测试名**（`DESKTOP-*`、`u1`、`probe_*` 全部禁止）。
3. **改 uid = 云端新增记录**，旧行不会自动消失，须 24 小时内从 `device-ledger.db` 的 `devices` 表删旧行（删前导出 csv）。

校验工具：`scripts\check-device-naming.ps1`（只读拉 `/api/devices` 输出违规清单）。

---

## 5. 发现冲突怎么办

1. **文件被对方改了（未提交）** → **停手、不覆盖**；登记 + 等人裁决。
2. **双方都已提交** → 用 **git merge**（有共同祖先时），**绝不用"拿我的文件覆盖你的"**。
3. **拿不准** → 停。宁可少做一步，不要制造一次覆盖。

---

## 6. 当前状态放哪（**本文件不存状态**）

状态不写在本文件，避免出现第二套记录。
"此刻在办什么"看 `git log -5 --format='%h %ad %s'` 与 `.workbuddy\memory\MEMORY.md` 及每日 daily log。

历史流水统一在 `ai-docs\archive\docs-all-2026-12-05.zip` 里，需要时解压查，不要再往 `ai-docs\docs` 写逐次流水。

---

## 7. 快速自检（开工前 30 秒）

```bash
git -C <你的工程> status --short          # 有没有别人未提交的改动
find <你的工程>/src -newermt '-15 minutes' -type f   # 最近 15 分钟有没有人在写
node scripts/version-guard.mjs status    # 版本锁在谁手里、今天改过几次号（§13）
node D:/DeepSeekHarness/workbuddy-deepseek-workbench/bin/wbds.mjs kickoff xingjikong   # 跨线便签：coordination 约定 + 待协商项
```
前三条任一有东西 → **先停，问清楚再动**。

> 第三条（2026-11-01 加，双线共用）：`kickoff` 直接列出 `shared/project/xingjikong/coordination`
> 的**正文**（超长时**头部截断**到约 2000 字，不取尾段；要看增量去直接读该条目）+ `projectNotes` + `counts`。
> ⚠️ 它是**便签墙不是闸** —— 不查不会拦你，但会撞车；撞车成本远高于一条命令。
> 边界：工作台只放跨线便签与待协商项，**状态以 `git log` + `.workbuddy/memory/` 为准**，不得往那里复制状态表。
> WorkBuddy 侧无 `wbds_*` 工具（那是 DSH 插件工具），只能用这条 CLI。

### 7.1 判断「某能力是否已实现」—— 必须 grep blob，不许读提交信息（2026-10-06 加）

```bash
git -C <你的工程> show HEAD:src/main.cpp | Select-String '关键字' | Measure-Object
```

**为什么**：mono 仓 `d5202ea` 提交信息写「紧急通知三档配色 + 不自动关闭」，
但 blob 内 `QPalette::Window` / `m_confirmBtn` / `paintEvent` 全部 0 处 —— 提交信息名不副实。
一条 `Select-String` 就抓到了；只读提交信息会误判成「已修好」，据此跳过真修复。
（详见 §8.1）

### 7.2 跨仓合并前，先确认对方没在动（2026-10-06 加）

```bash
git -C <另一仓> log -3 --format='%h %ad %s' --date=format:'%H:%M'
ls -t <另一仓>/src | head -3       # 或看 mtime
```

**为什么**：本轮 00:33 开始把 standalone 合进 mono，00:48 发现 WorkBuddy 同时在 standalone
做了反向合并（`474cdd5`）。两边结果恰好一致，但撞车本身就是 §0 警告的「两个 agent 同改一个文件」。
上次开工先查这两个仓的 `git log -3` + 文件 mtime，是成本最低的防撞车手段。

---

## 8. 已知冲突登记（发现即登记，不自动处置）

> 本节是**登记簿**，不是状态指针（指针只有一处，见 §6）。
> 登记 = 把"这里有坑"写下来，让下一个会话别重踩。**裁决权永远在人**。

### 8.1 `control-qt` 双仓分叉（2026-10-06 00:15 登记 · DeepSeek Harness）

**状态：✅ 已闭环（2026-10-06 00:55）** — 裁决见文末。保留原始登记以备查。

**现象**：`Stelarith-control-qt` 存在两个独立 git 仓，分叉于 `2335281`：

| | `D:\Stelarith\Stelarith-control-qt`（standalone） | `Stelarith-xingjikong-qt\Stelarith-control-qt`（mono 仓，gitlink 指向） |
|---|---|---|
| HEAD | `6e42550` | `d5202ea` |
| 独有提交 | **5** 个 | 7 个 |

**实质差异（逐 blob 核对，非看提交信息）**：

- standalone 独有 **`0733bf2` 单实例守卫 Global\+Local\+QLockFile 三道**（新增 `src/singleinstance.{h,cpp}`）。mono 仓**至今没有这两个文件**，仍停在 `Local\` 版 —— 跨会话（Session 0 计划任务 vs Session 1 手启）双开失效的老 bug。
- standalone `6f5d99c` 是**真正生效**的全屏通知实现（`setAutoFillBackground` + `QPalette::Window` + `m_confirmBtn` + `paintEvent` 圆角）。
- mono `d5202ea` 提交信息写「紧急通知三档配色 + 不自动关闭」，但 blob 内 `QPalette::Window=0 / m_confirmBtn=0 / paintEvent=0` —— 仍是失效的 `setStyleSheet` 背景写法。**提交信息虚报内容**，与 §7 自检规则同源风险。
- 两仓**各自实现了一遍** OTA + 版本号（mono `87006a1`+`0a2680b`，standalone `fc632ee`）—— 语义重复，merge 后需人工定哪份为准。

**根因**：mono 仓 `7b81b0a` 提交信息称「并入旧位置成果」，但**实际未并全**（`singleinstance.*` 从未进入 mono 仓）。当时的 10-05 状态记录也据此写成"已并入"。

**当前裁决（2026-10-06 00:55 闭环）**：

1. **✅ standalone → mono 已合并**：`git merge -X theirs FETCH_HEAD`（FETCH_HEAD=`0f0b066`），
   mono 仓提交 **`e9333ad`**，根仓 gitlink 由 `d5202ea` → `e9333ad`（根仓提交 **`246ed1c`**）。
   auto-merge 成功、冲突标记 0。`singleinstance.*` 首次进入 mono 仓。
2. **✅ 0.6.0 版本收敛成立**：`kAppVersion = "0.6.0"` 与 `installer.nsi VER = "0.6.0"`
   已一致入库（`474cdd5`），公网 `GET /api/devices` 返回 `version="0.6.0"` 已确认。
3. **⚠️ `d5202ea` 提交信息虚报 —— 不改写历史**。理由：rewrite 共享历史会破坏两边仓的
   共同祖先，且该提交仍可作为"合并前状态"的锚点存在。改法是把正确内容合进去
   （已完成），并在此处永久记录"这条提交信息名不副实"。**以后判断能力是否存在一律
   grep blob，不信提交信息。**

**双向合并结果**：standalone 侧 WorkBuddy 同日 `474cdd5` 做了反向合并（mono→standalone，
只改 4 文件：`.gitignore` / MSI / wixpdb / `gen-wxs.mjs`）。两边现已字节一致：
`main.cpp` / `singleinstance.{h,cpp}` / `CMakeLists.txt` / `installer.nsi` blob 哈希相同，
`dist/` 三个二进制 SHA1 相同。**双仓分叉已消除，standalone 为唯一实现**
（WorkBuddy 在三个 mono 子仓各放了一个 `DEPRECATED-勿再修改-2026-10-06.md`）。

**验证证据（本轮实跑，非推演）**：

- CMake 配置 exit 0；`cmake --build Release` exit 0；`singleinstance.cpp` 全新编译成功
  （`[2/4] Building CXX object ... singleinstance.cpp.obj`），产物 340,480 B。
- blob 核对：`QPalette::Window=1`、`m_confirmBtn=6`、`paintEvent=5`、`self_update=6`、
  `singleinstance=3`、`QApplication=3`、`kAppVersion="0.6.0"` 全在。
- **单实例三道闸实测**：PID 6664 拿锁成功（连云端、注册 v1、托盘就绪、推帧）；
  PID 31528 被拒，stderr 打印「已有另一个实例占着互斥体 `Global\StelarithAgentQt_Singleton`
  → 本次启动退出」并弹出原生 MessageBox「星集控 · 被控端」；全部实例退出后锁释放，
  新实例可重新获取锁。
- **通知三态实测**（云端 `/api/instructions` → TEST1）：`severity=urgent` / `remind` /
  `emergency_confirm` 三条全 HTTP 200；云端事件 `3595/3596/3597`
  「设备真实执行回执 action=notify result=done」。
- **生产状态核实**：`CLOUD_WS_TOKEN` 已是 64 字符强随机（不再是 `dev-cloud-token`），
  公网 `control.245959623.xyz/api/devices` 无令牌→401、带令牌→200。

**未验证项（如实记账）**：

- **跨会话（Session 0 计划任务 vs Session 1 手启）双开那条没验到**：计划任务
  `StelarithAgentQt` 处于 Ready 未运行，本机只有一个交互会话可比对。
  同会话双开已验通；跨会话是 `Global\` 命名空间的设计目的，但缺实证。
- **通知视觉未截图核验**：只确认 agent 收到并回执 done，红/绿底色与确认按钮的
  实际渲染需肉眼在屏幕上看。
- `deploy/translations/` 30 个 `.qm` 删除后未跑干净机实装。
- OTA 下载→安装→重启全链路从未验通（`latest:null` 从未发布过版本）。
- 本轮起的测试实例已停，`C:\Program Files\Stelarith\` 生产实例未运行（未动，遵守铁律 4）。

**教训（写进以后的自检）**：判断"某改动是否存在"时**必须 grep blob 本体**，不能信提交信息。
本次靠 `Select-String 'QPalette::Window'` 一条命令就发现 mono `d5202ea` 名不副实 ——
只读提交信息会误判成"已修好"。已写进 §7 自检。

**另一条流程教训**：合并前应先确认**对方是否已经在动**。本轮 00:33 开始合并，
00:48 发现 WorkBuddy 同时做了反向合并（`474cdd5`）——结果是对的，但撞车本身就是
§0 警告的"两个 agent 同时改同一个文件"。下次跨仓操作前先 `git log -3` + 看文件 mtime。

**已执行的清理**（仅 mono 仓**工作区未提交**改动，均非入库内容，已备份确认后再删）：

- 丢弃 `src/main.cpp` 61 行未提交改动 —— 与 standalone `6f5d99c` **重复劳动**（同一段 palette 背景 + 确认按钮 + paintEvent）
- 删 `test-notify.cpp`（7325 B）—— 独立通知预览测试壳；用户 2026-10-05 原话「为什么要浪费时间重新写一个？」
- 删 `build-test/`（7 项）—— 配套构建目录
- 删 `_probe/{fix-bg,fix-notify,insert-paint,ws-test}.*` —— 本轮探测脚本

**§7 自检规则已扩充（2026-10-06 本轮加的）**：判断"某能力是否已实现"时**必须 grep blob 本体**，
不能读提交信息。已把 `Select-String` 一条命令加进自检清单 —— 只读提交信息会误判成"已修好"。

---

### 8.2 `class_admin.cpp` 被外部修正一行 include（2026-10-24 09:50 登记 · WorkBuddy）

**现象**：本会话 Write `Stelarith-viewer-qt/src/class/class_admin.cpp` 时第 2 行是
`#include "viewerbackend.h"`（无注释）；构建失败（C1083 找不到头）后读文件，
该行已变成 `#include "../viewerbackend.h"   // logf / ViewerBackend（与其他 src/class 文件同口径）`。
其余 91 行与本会话写入逐字一致。文件是**未跟踪新文件**（无历史版本可 diff），
构建脚本 `_build_viewer.py` 无任何 patch 源码逻辑 ⇒ 写入者无法确证
（疑似平台在网络错误恢复间隙的自动修正，无证据）。

**处置（§5 精神：不覆盖、登记、继续）**：保留该修正（`../` 正是子目录 TU 的
正确写法，覆盖回去=把正确改错）；本次不覆盖、不追写。**若后续发现同一文件
再次出现非本会话改动，立即停手并上报用户。**

---

## 9. 全局 UI 构建红线（2026-10-22 立 · 用户点单「全局统一」）

> **目的**：不让 AI 一个页面一个页面地"猜"样式。所有星集控 QML 界面必须长在
> **同一套骨架 + 同一套零件 + 同一套规则**里。本节对所有 AI 会话生效，
> **优先级高于任何页面临时发挥**；与上文铁律冲突时，UI 相关以本节为准。
>
> 落地背景：外部规范（Theme.qml 单例 / AppButton / AppCard / AppDialog / AppTopBar /
> MainWindow 骨架）在本项目**逐一映射到既有唯一实现**，不新建第二套——
> 两份实现必然漂移，那正是"全局统一"要消灭的东西。

### 9.1 全局页面骨架（只有三种，不许发明第四种）

| 规范骨架 | 本项目唯一实现 | 说明 |
|---|---|---|
| **主框架 MainWindow** | `Stelarith-viewer-qt/qml/shell/MainWindow.qml` | 管理端唯一应用外壳：240 侧栏 + 64 顶栏 + 内容区（边缘 padding 24）+ 32 状态条 + SideSheet/Toast 上层 |
| **弹窗遮罩 Modal Overlay** | `Stelarith-shared-qml/ui/AppDialog.qml`（居中模态）+ `qml/shell/SideSheet.qml`（右侧抽屉） | 模态一律 AppDialog（或 QtShadcn `ShadcnDialog`）；设备详情抽屉用 SideSheet |
| **OOBE 独立窗口** | `Stelarith-control-qt/qml/oobe/`（被控端首次引导） | 无侧栏，居中流式；管理端 `qml/layout/OobeConfig.qml` 同理 |

**新页面 = 在 `qml/pages/` 新增一个文件 + 在 MainWindow 里挂载（StackLayout/Loader）。**
禁止：自绘侧栏/顶栏/状态条、新建第二个应用外壳、在页面里另起一套布局。

### 9.2 设计令牌（唯一令牌出处 `Stelarith-shared-qml/ui/theme/Theme.qml`）

> 2026-11-25 勘误：旧版本节写「唯一令牌文件 `ui/Md3.qml`、旧 Theme.qml 已退役并入 Md3.qml」——
> **事实正好相反**。Md3 体系已整体退役（2026-10-29 两端全量 QtShadcn；2026-10-31 meta `c0b884c`
> 删除 `ui/md3/` 13 件），`Theme.qml` 是现役唯一令牌出处。UI 库本体是仓库内 `ui/qtshadcn`
> （shadcn/ui 体系，`import QtShadcn`），`ui/App*.qml` 是其上的项目包装层。**本项目不是 MD3。**

- 颜色 / 形状 / 间距 / 字阶 / 动效**全部从 Theme 取**（`Theme.color.*` / `Theme.radius.*` /
  `Theme.spacing.*`）。Theme 是 `pragma Singleton`，全局可达；深浅由主外壳唯一写入口
  `Theme.dark = darkMode` 切换——**禁止新建第二个令牌文件**。岛侧例外：`island/IslandTheme.qml`
  是非单例实例（岛需深浅并存），令牌与 Theme 对齐但实现独立，不可互相直连。
- **零硬编码**：颜色、字号、圆角、间距禁止写字面量（唯一定义处是 Theme.qml 自身的调色板）。
- **骨架结构尺寸**（侧栏 240 / 顶栏 64 / 导航项 56 / 状态条 32 / Toast 偏移 28 等）
  以组件内 `readonly property` **命名常量**集中声明，禁止散落魔法数。
- **间距刻度只有 4/8/16/24/32**。既有布局里不在刻度上的
  微调值（6/12/20）legacy 保留但**不得新增**；新代码一律取刻度值。

### 9.3 全局组件库（只能用这些；严禁原生控件）

| 规范名 | 本项目组件（出处） | 规格 |
|---|---|---|
| AppButton | `ui/AppButton.qml`（包装层）或 QtShadcn `ShadcnButton` | 高 md=40 / sm=32；变体 primary/solid/secondary/destructive/ghost；被控端主操作用 solid（去紫） |
| AppCard | `ui/AppCard.qml` 或 `ShadcnCard`（CardHeader/CardContent/CardFooter 组合） | 圆角 `Theme.radius.lg`、无边框、靠底色差分区 |
| AppDialog | `ui/AppDialog.qml` 或 `ShadcnDialog` | 居中模态、背景变暗 + 进场动效 |
| AppTopBar | `qml/shell/PreviewTopBar.qml`（由 `PreviewConsole` 装配） | 高 64、surface 底 |
| Chip | `ui/AppChip.qml` 或 `ShadcnBadge` | 筛选 chip 一律用它 |
| Snackbar | `ui/AppSnackbar.qml` 或 `ShadcnAlert` | — |

- **禁止手绘控件（2026-12-04 用户点单「qtshadcn 永远的神，永远不要手绘」）**：
  滑块 / 开关 / 进度 / 标签 / 按钮 / 卡片一律用 QtShadcn 组件（`ShadcnSlider`、`ShadcnSwitch`、
  `ShadcnProgress`、`ShadcnLabel`、`ShadcnButton`、`ShadcnCard`），**不许用 `Rectangle` 拼控件本体**。
  组件不够用（要加粗手柄、要竖排等）→ 改 `ui/qtshadcn` 里的组件加属性，不另起一套。
  `Rectangle` 只允许做纯装饰底板/分割线，且优先 `ShadcnCard` / `ShadcnSeparator`。
- **改 QtShadcn 组件必须重编插件**：`qmldir` 里 `prefer :/QtShadcn/`，运行时优先用编进
  `QtShadcnplugin.dll` 的 qrc 副本，改磁盘上的 qml 对已装客户端**无效**。改完执行
  `cmake --build Stelarith-control-qt/build --target QtShadcnplugin QtShadcn` 再分发。
- **严禁直接使用** QtQuick.Controls 的 `Button` / `TextField` / `Switch` 默认样式；
  一律用上表组件（App* 或 Shadcn*）。既有特许：TopBar 班级下拉用原生 `Menu`（项目没有自带下拉框，
  2026-10-21 决议；新场景可用 `ShadcnDropdownMenu`/`ShadcnSelect`），新增场景先问再扩。
- **按钮圆角例外（已登记）**：监控中心与 ActionBar 的方角按钮（radius 12）是用户
  2026-10-19 明确点单（AppButton 支持 `radius` 局部覆写）；**新代码默认 `Theme.radius.md`**，
  要方角必须在注释里引用本条。

### 9.4 排版与色彩法则

- **层级排版**：卡片标题加粗大号 / 正文常规 / 辅助小一号 / 读数最小。字号以组件内
  命名常量集中声明（App* / Shadcn* 已内置档位，如 `ShadcnLabel.Size.Small`）。禁止所有字一样大。
- **无边框原则**：严禁 `border.width` / `border.color`。区块隔离靠
  `background ↔ surface ↔ surfaceVariant` 色差 + 圆角 + 极微投影。既有特许（改前先读注释）：
  DeviceCard 选中描边、AppChip 未选描边、Sidebar/TopBar 发丝分隔线（分隔线不是边框）。
- 品牌点缀色 = 令牌 `Theme.color` 语义位，禁止再写品牌色字面量；被控端经
  `Theme.neutralAccent = true` 全局去品牌紫（2026-10-30 用户点单）。

### 9.5 动效法则

- 颜色变化必须 `Behavior on color { ColorAnimation { duration: Theme.motion.fast } }`
  （时长走令牌，不写死数字）。
- 弹窗弹出必须背景变暗 + 微小缩放（AppDialog / ShadcnDialog 已内置），**禁止生硬闪现**。
- hover/press 用透明度叠加或 `Theme.motion.hoverScale/pressScale` 微缩放，不改底色——
  改底色是"塑料感"主因（DeviceCard 注释有完整说明）。

### 9.6 执行与门禁

- 文案门禁：`node Stelarith-shared-qml/scripts/test-ui-terms.mjs`（禁用词进仓库即红）。
- UI 合规靠 **review + 运行时探针**：qmllint 查不出"给组件传了不存在的属性"导致的
  整页崩（2026-10-21 事故，见 TopBar.qml 注释）——**改完必须真跑截图**。
- 只改 QML 不改 C++ 时：`viewer_qml_sync` / `agent_qml_sync` 同步 build/qml，
  否则跑的是旧件。

---

## 10. 工程架构红线（2026-10-22 立 · 用户点单《全局统一设计规范》）

> **适用范围**：所有在本目录写 C++ / QML / 云端 JS 的 AI 会话。
> **与 §9 的分工**：**§9 管"界面长什么样"，§10 管"代码怎么组织"**。
> 两者冲突时——**样式问题听 §9，结构问题听 §10**。
>
> **落地前提（先看这段，别重建轮子）**：外部规范里要求新建的东西，本项目**大半已有唯一实现**：
> QML 模块化引用（`import "components"` 等，见 10.3）**已全面落地**；
> 组件库（AppButton/AppCard/AppDialog）**已映射到 `ui/App*.qml` + QtShadcn（`ui/qtshadcn`）唯一出处**（见 §9.3）。
> **在 §10 框架下新增能力 = 扩充既有实现，不是另起一套。两份实现必然漂移。**

### 10.1 命名表（照抄，不许自由发挥）

| 类型 | 风格 | 本项目实测 | 处置 |
|---|---|---|---|
| C++ 类名 | PascalCase | ✅ 已遵守（`VncClient` / `ScheduleModel` / `FileDialogs`） | 维持 |
| C++ **文件名** | PascalCase | ✗ 历史大量 snake_case / 全小写（`screen_capture.cpp`、`edge_tts.cpp`、`viewerbackend.cpp`、`vnc_client.cpp`） | **新文件一律 PascalCase 且与类名一致；老文件不重命名**——重命名会切断 git 历史与 blame，收益不抵成本 |
| C++ 变量 / 函数 | camelCase | ✅ 已遵守（`stelarithHideChildConsole`、`isPlayAllowedNow`） | 维持 |
| C++ 成员变量 | `m_` 前缀 | ✅ 已遵守 | 维持 |
| QML 组件文件 | PascalCase | ✅ 已遵守（`AppCard.qml` / `AppChip.qml` / `ShadcnCard.qml`） | 维持 |
| QML 页面 | PascalCase + `Page` | ✅ 已遵守（`ControlPage` / `AgentSettingsPage`） | 维持 |
| QML 属性 / 函数 | camelCase | ✅ 已遵守 | 维持 |
| 云端路由 | kebab-case | ✅ 已遵守（`/api/device/activate`、`/api/interact/song-requests`） | 维持 |

### 10.2 目录按职能归档（已建雏形，继续往里搬）

现状（2026-11-06 复核）：`Stelarith-control-qt/src/` 下 ws / ffmpeg 媒体 / OTA / VNC / automation / feedback / schedule / island / policy 等已各有职能目录；
`main.cpp` 已从 9026 行拆到 **4399 行**（只做装配），新代码一律进 `src/<domain>/`。
⚠️ 历史措辞「ws/ffmpeg/OTA/VNC 仍全部堆在 main.cpp」已作废，不要据此再把新逻辑塞回 `main.cpp`。

- 新代码**必须**进职能目录（`src/<domain>/xxx.{h,cpp}`），不许再往根目录或 `main.cpp` 里加文件。
- 拆 `main.cpp` 的原则（见 10.8）：**搬家不改逻辑**——每搬一个域，构建 + 离屏自检绿灯 + 单独提交。

### 10.3 QML 引用：已模块化，禁止退回相对路径

**现状：全库已用"目录即模块"**——`main.cpp` 里 `addImportPath` 注册后，任意深度的 QML 直接写
`import "components"` / `import "components/theme"` / `import "island"` / `import "schedule"` / `import "pages"`。
全库最深引用仅 **2 跳**（`../../components`），**没有任何 `../../../` 灾难**。

- ✅ 继续用目录导入。禁写三级以上相对路径；见到有人写 `../../../` 直接打回。
- 组件出处只有 **shared-qml 构建期拷入的 `qml/components/`** 一处，**禁止新建第二个组件目录**。

### 10.4 C++ 前向声明（改头文件不再引发全量重编译）

- **头文件里只要能用指针 / 引用 / 值参声明解决，就必须 `class Foo;` 前向声明，禁止 `#include "Foo.h"`。**
- `#include "Foo.h"` 只允许出现在 `.cpp` 里。
- 例外：继承（`class A : public B`）、模板实例化、inline 函数体内用到成员——这三样必须 include。
- 现状：viewer 侧已有 29 处前向声明，但**未成文、靠自觉**；本条生效后按此执行。

### 10.5 文件规模红线（有门禁，不是口号）

| 类型 | 红线 | 来源 |
|---|---|---|
| `.h` | 300 行 | 规范 |
| `.cpp` | 600 行 | 规范 |
| `.qml` | 200 行 | 规范 |
| `.js` / `.mjs` | 600 行 | 本项目自定（规范未覆盖云端） |

**门禁**：`node Stelarith-shared-qml/scripts/test-file-size.mjs`
（本机安全策略偶会拦 node 直跑 —— 被拦时用受管 Python `subprocess` 包装，同 `publish-release` 的既定做法）

三段式判定，**不是一刀切判红**（一刀切会让门禁第一天就全红，结局必然是被关掉）：

1. 白名单内 + 行数**没变胖** → warn，允许存在；
2. 白名单内 + **比登记时还长了 1 行** → **error**（烂地基上不许再叠叠乐）；
3. 白名单外 + 超线 → **error**（新代码一律从严）。

白名单 = 拆分台账 `Stelarith-shared-qml/scripts/fixtures/oversize-legacy.json`（2026-11-25 重建 **59 项**，
每项只留一行 `next` 动作）。**拆完一项就从台账里删一项**——台账只许变短，不许变长。
历史长文已移到 `ai-docs/archive/oversize-history-2026-11-25.json`，不再把提交日记塞进 JSON。

### 10.6 禁上帝类

出现下列任一信号即为上帝类，**必须按业务拆**（`ClassService` / `DeviceService` / `AudioService` 这种按域拆，
不是按"helper / util / manager"这种横切词拆）：

- 单文件 `Q_INVOKABLE` > 30，或顶层定义（函数/类/命名空间）> 60。

**已挂号（白名单内，按 P1 优先拆）**：

| 文件 | 信号（2026-11-25 门禁实测） |
|---|---|
| `Stelarith-control-qt/src/main.cpp` | 4399 行 / 120 个顶层定义 |
| `Stelarith-viewer-qt/src/viewerbackend.{h,cpp}` | 头 1126 行 / 70 个 `Q_INVOKABLE`；实现 2409 行 / 73 个顶层定义 |
| `Stelarith-control-qt/src/island/island.cpp` | 2871 行 / 75 个顶层定义 |
| `Stelarith-shared-qml/island/IslandRoot.qml` | 2803 行 |

### 10.7 数据契约：C++ 喂给 QML 的列表必须强类型

- **列表数据一律 `QAbstractListModel` / `QAbstractTableModel` 子类 + `roleNames()`，
  严禁把 `QVariantMap` / `QJsonObject` / `QVariantList` 当模型传给 QML。**
- 现状（2026-10-22 实测）：`control-qt` **0 个 Model**，`main.cpp` 里 **108 处** `QVariantMap`/`QJsonObject` 直喂 QML；
  `viewer` 全端 138 个 `Q_INVOKABLE`。**这是当前最疼的一条**——QML 侧无类型、无补全、无编译期检查，
  改一个字段名要全库猜哪里在读。
- **2026-10-27 QML 侧审计（见 §10.9）**：全库 QML/JS 搜 `WebSocket`/`XMLHttpRequest`/`fetch`/`JSON.parse`/`encodeURIComponent` ——
  结论：QML **几乎不直连网**。MonitorPage/ControlPage 里的 "WebSocket" 仅是注释（旧 viewer 的远控画面走 C++ `image://vnc/live` provider；
  2026-11-06 更正：该 viewer 已停用，现役远控由 `H264Streamer` 产生 v1 frame/JPEG 二进制帧经 WS 中继，`STE_USE_LIBVNCSERVER` 默认 OFF，QML 全程不直连网）；
  CameraBindDialog/NotifyDialog 走 `backend.sendAction(...)`（C++ 桥）。**唯一真·QML 侧违例是
  `Stelarith-viewer-qt/qml/pages/class/ClassTimetablePane.qml` 两处 `JSON.parse`**，解析 C++ 经信号 / `readTextFile`
  丢来的**原始 JSON 字符串**——这正好印证本条：C++ 把原始 JSON 丢给 QML 解析，正是 §10.7 要消灭的反模式。
  修法：C++ 改传强类型 Model / 对象（归入 §10.8 步 2/3）。SvgIcon.qml 的 `encodeURIComponent` 仅用于拼
  `image://svgicon/` URI（颜色 tint 给 image provider），非网络、非业务，属可接受。
- **正解样板（照抄它）**：`Stelarith-viewer-qt/src/schedule/{schedule,subject,timeslot}_model.h`
  —— 它们就是这个规范第 5 条要求的形态，已经跑在产线上。
- 迁移顺序：从**设备清单**这一个最高频列表开始，新旧字段双轨过渡，不一次性切。

### 10.8 破局路线（大动作等点单，不许擅自开工）

| 步 | 内容 | 状态 |
|---|---|---|
| 0 | 立规矩（§10 + 规模门禁 + 46 项台账） | ✅ **已完成（2026-10-22）** |
| 1 | 拆 `main.cpp`：按指令域搬家（media / ota / devices / ws），只搬不改逻辑，每域一提交 | 待点单 |
| 2 | 设备清单 `QVariantMap` → `QAbstractListModel`，双轨过渡 | 待点单 |
| 3 | `viewerbackend` 按业务拆 Service；`Main.qml` / `CameraCenter.qml` 抽子组件 | 待点单 |
| 4 | QML 侧审计 + 封杀令（§10.9）落地：加 `qml-no-network` 门禁（禁 `XMLHttpRequest` / `WebSocket` / `fetch` / `JSON.parse`） | 审计✅ 2026-10-27；门禁待点单 |
| 5 | `ClassTimetablePane.qml` 去 `JSON.parse`：C++ 改传强类型 Model/对象（并入步 2/3） | 待点单 |

**纪律**：第 1/2/3 步都是结构性改动，**开工前必须拿到明确点单**（哪个域、哪个文件、要不要同步发版）。
自己顺手发现的问题只登记、只上报，不动手。

### 10.9 QML 纯净 UI 铁律 · 封杀令（2026-10-27 立 · 用户点单）

> **一句话**：**QML 只画图、只接收点击；所有脏活累活（网络 / JSON 解析 / Win32 / DB / 日志）都在 C++。**
> 与 §10.7 是同一枚硬币的两面：§10.7 管「C++ 怎么把数据喂给 QML」（强类型），本条管「QML 自己不许干什么」。

**绝对边界**
- **C++（大脑与神经）**：WebSocket/HTTP 通信、JSON/Protobuf 解析、VNC 数据包、Win32 API（杀进程/抓屏）、
  本地 DB 读写、日志。**绝不允许阻塞 UI 线程**（耗时任务进子线程）。
- **QML（皮肤与五官）**：只「看」和「点」。把 C++ 经 `Q_PROPERTY` 传来的数据画出来；用户点击呼叫 C++ 的
  `Q_INVOKABLE`。**不解析数据、不连网、不判断业务逻辑。**

**【QML 架构红线指令 / 封杀令】—— 写任何 QML 时强制生效**
1. **纯净 UI 原则**：QML 文件中**绝对禁止**出现 `XMLHttpRequest`、`WebSocket`、`fetch` 等任何网络请求代码。
   （`image://<provider>/...` 这种 C++ 图像提供者是允许的，它不是网络。）
2. **绝对禁止处理业务逻辑**：QML 不允许解析原始 JSON 字符串（`JSON.parse`/`JSON.stringify` 处理业务数据），
   不允许做复杂数据计算。所有计算在 C++ 完成后，通过强类型属性（`Q_PROPERTY`）或数据模型
   （`QAbstractListModel`）传给 QML。
3. **统一入口**：QML 的交互（点击、滑动）**只能**调用 C++ 注入的 `Q_INVOKABLE` 方法（如 `backend.sendAction(...)`）。
4. **禁止阻塞**：C++ 传给 QML 的数据处理必须轻量；所有耗时任务（读文件、网络请求）必须在 C++ 子线程完成，
   QML 侧不得出现 `while`/同步等待/同步 IO。

**正确骨架（照抄）**
- 状态展示：`Q_PROPERTY(Type name READ ... NOTIFY ...)` → QML 直接绑 `backend.name`，变化自动刷新。
- 用户动作：`Q_INVOKABLE void sendXxx(...)` → QML `onClicked: backend.sendXxx()`，**只发指令、不管结果**。
- 列表数据：`QAbstractListModel` 子类 + `roleNames()`，QML `ListView`/`GridView` 直接 `model.deviceName`；
  C++ 数据变 → `dataChanged` → QML 瞬时重绘。**严禁**把 `QVariantMap`/`QJsonObject`/`QVariantList` 当模型传（见 §10.7）。

**2026-10-27 审计结论**：本库 QML 已约 90% 合规（仅 `ClassTimetablePane.qml` 两处 `JSON.parse` 解析 C++ 丢来的原始
JSON 字符串，属 §10.7/§10.9 要消灭的反模式，见 §10.8 步 5）。后续靠 §10.8 步 4 的 `qml-no-network` 门禁守住，不靠人肉 review。

---

## 11. 工程卫生与对话风格（2026-11-25 立）

> 完整版：`ai-docs/工程治理与协作风格-2026-11-25.md`。本条只放会立刻用到的硬规则。

1. **单一出处**：一个主题只留一份现行文档/组件；复制件必须由构建生成，不进源树。
2. **根目录只允许** `.gitignore`、`AGENTS.md`、`PROJECT_MAP.md` 与明确密钥文件；
   `.obj` / `.tmp*` / `_probe` / `%SystemDrive%` 一律不进根。
3. **台账只许变短**：`oversize-legacy.json` 每条只留一行动作；提交日记进
   `ai-docs/archive/`，不许再塞回 `plan`。
4. **新代码不登白名单**：新增超限当场拆；确需登记必须用户确认，禁止 `--update-whitelist` 洗白。
5. **注释解释 why**：单段 ≤3 行；不写提交日记、不写「+27/-13」、不拿日期当权威。
6. **对话结论先行**：先报「做完/没做完/卡点」，再给 `path:line`、命令、数字、截图；
   验证与未验证分开写。
7. **批量推进**：一次给 3–5 个可执行项 + 默认建议，不一件一问；用户纠正先改源，不辩护。
8. **不拿旧注释/旧文档当裁决**：先 grep 当前源与 `CURRENT` 文档，历史只作参考。
9. **改动边界**：用户点 A，不顺手改 B；发现 B 有问题只登记，等点单。
10. **每刀收工**：构建/门禁/探针证据 + commit message（含未验证项）；不把「构建过」说成「功能对」。
11. **门禁先对齐事实**：白名单/fixture/基线过期就更新到当前事实，并写明依据；不放宽判定标准，
    更不为过门禁删测试。2026-11-25 全量 15 件已全绿，红了先修或拆债，不带红开发。

---

## 12. 管理端 / 被控端边界（2026-11-27 立 · 用户点单"怕把管理端和被控端混淆"）

> 一句话：**浏览器里看到的是管理端，教室机托盘里的是被控端。两者不共用界面，也不共用入口。**

| 形态 | 在哪 | 干什么 | 不干什么 |
|---|---|---|---|
| **被控端 `StelarithAgent`** | 教室机 `C:\Program Files\Stelarith\`（Qt 托盘） | 执行云端指令、推帧、上报状态 | **不做管理界面**，不让人登录去配班级/校区；界面里不出现"管理"字样 |
| **管理端 Web**（`/admin` 管理台、`/org` 组织管理） | 任意浏览器：`https://control.245959623.xyz/org` | 看设备/在线数、改校区班级归属、发指令、看事件、OTA | 不做实时高帧画面（那要 Qt） |
| **管理端 Qt viewer** | 老师机 `Stelarith-viewer-qt` | 实时画面墙、多路并发监控 | **不承担组织管理**（性能导向，不要往这里加校区/班级表单） |

判定口径（新需求先问自己属于哪一栏）：
- 要"随时、随处、不装软件、手机也能开" → Web（`/admin`、`/org`）。
- 要"多路画面、低延迟、大屏墙" → Qt viewer。
- 要"跑在教室机、跟着设备走" → 被控端，且**永远不是给人操作的管理界面**。
- 同一功能只允许落在上表某一处；两处都做 = 造第二套实现，直接打回。

现状（2026-11-27）：`/org` 已上线（校区卡片 + 班级挂载/移动/摘除 + 未归属对账栏 + 新建校区），
复用管理台同一把 `admin_token`；手机与电脑都能用，无需安装。

### 12.1 Web 管理面视觉基线：浅色（2026-11-28 用户点单「就这种挺好」）

> 基准样本：`/org` 组织管理页截图（`D:\Stelarith\_landing_shots\admin-org.png`）。
> 用户原话「你前面的东西不是搞得挺好，为什么搞一些黑色」「就这种挺好呀」。

- **统一浅色**：浅灰底 `#f4f4f6`、白卡片 `#fff`、正文 `#18181b`、次要 `#71717a`、
  分割线 `#e6e6ea`、主按钮黑 `#18181b`、在线绿 `#16a34a`、圆角 12。
- **禁止深色主题**：`admin.html` 的 2025 旧深色皮（`#0f1117` 底）已退役（`LIGHT-THEME-20261128`）；
  任何页面不得再加 `prefers-color-scheme: dark` 分支——那会让同一套后台一半白一半黑（`org.html` 已删）。
- **新 Web 页从这套 token 起步**，不复用旧深色变量；数据展示优先「大数字统计 + 白卡分组 + 未归属对账栏」的 org 版式。
- 存量事实：`admin.html` 已完成换肤但结构仍是老式表单堆叠，与 `/org` 的版式还有差距；
  **要大改 admin 版式须单独点单**，不许顺手重排。

---

## 13. 版本控制体系（2026-12-03 立 · 用户点单「两个智能体都能看、严格限制增长、改号前通知」）

> 全文与命令示例：`docs/协作/版本控制体系.md`。本节只放**会立刻用到的硬规则**。

**版本号唯一出处**：仓库根 `VERSION`（一行 `X.Y.Z.W` **四段**：大版.中版.小版.补丁，可带 `-dev`/`-rc.N`/`-release`；三段号仍可读，不许写新三段号）。
其余六处（control 的 `CMakeLists.txt`+`main.cpp`、viewer 的 `CMakeLists.txt`+`main.cpp`、
cloud 的 `package.json`+`package-lock.json`）**全是生成物**，只由 `node scripts/version.mjs set <版本>` 写，
**任何人手改一个字都算违规**。

**三条铁律**
1. **改号先占锁**：`node scripts/version-guard.mjs claim --to <版本> --reason "为什么"`。
   锁带 30 分钟租约，`.coord/version-lock` 状态同树可见 —— 这就是「通知另一个智能体」的载体，
   对方跑 `status` 就看见谁在改、改到哪、为什么。
2. **改号只走闸门**：`... bump --to <版本>`。它做策略校验 → 调 `version.mjs` → 记账 → 放锁。
   手改版本字面量会被 pre-commit 直接拒收（根仓与 control 仓都已装钩子）。
3. **开工先看锁**：任何涉及版本/发版的活，第一步跑
   `node scripts/version-guard.mjs status`（§7 自检清单里也加了这条）。

**增长上限**（`scripts/fixtures/version-policy.json`，改它等于改规矩）
- 每日 patch 递增 ≤ **2** 次，两次之间 ≥ **60** 分钟
- **禁止**跳号、**禁止**降级、**禁止** major
- minor（`0.6.x → 0.7.0`）必须带 `--approved-by <谁批准>`，即用户点头

**渠道 dev / release（2026-12-03 用户点单）**

| 渠道 | 形态 | 用途 | 配额 |
|---|---|---|---|
| dev | `0.6.96-dev` | 日常自用/自测/真机 | 每日 ≤20，无间隔 |
| release | `0.6.96-release` | **生产只认这个** | 每日 ≤2，间隔 ≥60 分钟 |

```bash
node scripts/version.mjs bump --stage dev    # 开新一轮：0.6.95 → 0.6.96-dev
node scripts/version.mjs release             # 同号晋升：0.6.96-dev → 0.6.96-release
```

比较序 `dev < alpha.N < rc.N < 裸号 < release`，跨号时 patch 优先。
JS（`scripts/version-compare.mjs`）、OTA（`src/ota/ota_update.cpp`）、插件兼容（`src/plugin/plugin_market_filter.h`）
**三处实现必须同序**，靠 `node scripts/test-version-naming.mjs`（现 71 条断言）锁死。

**发布通道与版本号必须对得上**：`publish-release.mjs` 拒收 dev 号发 beta/stable、拒收 release 号发 dev；
设备通道 `dev` 可见全部构建，`stable` 只见 stable 档。**插件与功能模块（TTS 扩展等）同规则**，
`plugins.json` 的 `version` 合命名、`minAgentVersion` 不许写 dev 号。

**现行版本**以仓库根 `VERSION` 为准（本文件不记具体号，避免过期），六处副本由 `version.mjs` 同步。
历史欠账：`0.6.87～0.6.94` 这 8 个号空缺（当年 control 被手改到 0.6.95，无记录），
用户选 B **追认 0.6.95** 为正式版本，已用 `reconcile` 记账（`kind=reconcile`）。
`drift` 策略已从 `warn` 升为 **`block`** —— 副本与 VERSION 不一致，提交直接被拒。
`reconcile` 的豁免只此一次，此后一律 `claim` + `bump`。
