# 星集控 · 超级云端一体化运行包

把星集控云端（Stelarith-cloud）从"要懂 Node 才能布"变成
**解压 → 双击 → 浏览器里管**。

---

## 这是什么

一个自包含目录，含四样东西：

| 目录 | 内容 | 为什么在里面 |
|---|---|---|
| `runtime/node.exe` | Node 运行时 | 目标机不用装 Node |
| `runtime/python/` | Python 运行时 | 启动器用它，目标机不用装 Python |
| `app/` | 星集控云端源码 + `ws` 依赖 | 唯一的业务逻辑 |
| `console/` | 控制台单页 | 管理界面，一个 HTML |

配套两个脚本：`supercloud.py`（命令行）与 `launcher/*.vbs`（双击启动）。

---

## 三步跑起来

1. **双击 `launcher/初始化.vbs`** —— 建目录、生成配置、生成四把随机令牌。
2. **双击 `launcher/启动控制台.vbs`** —— 浏览器自动打开控制台。
3. 在控制台里填 **对外地址**（比如 `https://cloud.your-school.edu.cn`），
   点 **保存并重启云端**。

控制台令牌在 `config/supercloud.json` 的 `tokens.consoleToken`；
初始化那一屏也会打出来，抄下来。

---

## 命令行（等价能力，排障时用）

```
python supercloud.py init                  # 首次初始化
python supercloud.py doctor                # 体检：缺什么 / 哪冲突 / 怎么修
python supercloud.py serve --open          # 起控制台
python supercloud.py start | stop | restart
python supercloud.py status                # 运行状态
python supercloud.py probe                 # 健康探测
python supercloud.py backup [--plain]      # 立即备份
python supercloud.py tokens [--regenerate] # 看/换令牌
python supercloud.py env                   # 导出 cloud.env（只看）
python supercloud.py setup
python supercloud.py snapshot                 # 一次性输出全部状态（JSON），桌面控制台用
python supercloud.py setup-apply --site "某校" --base https://cloud.example
python supercloud.py enroll-issue --label "高一(3)班" --uses 1 --ttl 72                 # 初始化路径：五步各自完成没
python supercloud.py enroll                # 接入凭证：列出
python supercloud.py enroll issue --label "高一(3)班" --uses 1 --ttl 72
python supercloud.py enroll revoke --id enr_xxx --reason "换机器"
python supercloud.py enroll consume --code K7QM-3XPD-9RTW --uid CLASS-X
```

`doctor` 是最该先跑的一条：它把"双击没反应"翻译成一张清单。

---

## 初始化路径（控制台「初始化」页 / `setup` 命令）

每一步的「已完成」都是**算出来的**，不是点出来的：

| 步骤 | 判据 | 说明 |
|---|---|---|
| 站点身份 | `site.name` 非空 | 能让自己认出来的名字 |
| 对外地址 | `publicBase` 形状合法 且 不是我方官方域名 | 本机证不了「外网能不能访问到你」 |
| 令牌 | 四把都不弱（≥16 字符、非默认值） | 点「重新生成」会自动补齐 |
| 服务自证 | 云端在跑 **且** 四项探测全过 | 看服务能不能回应，不看进程还在不在 |
| 接入凭证 | 签发过 且 至少一台设备真核销过 | 以真核销为准，不以发过几张纸为准 |

第 2 步是唯一一处**必须由你确认**的：本机再怎么探测也只是从 `127.0.0.1` 打自己，
穿不透反向代理与防火墙。假装验过，只会让人在装机现场才发现连不上。

---

## 接入凭证（控制台「接入设备」页 / `enroll` 命令）

要让「谁都能装」变成「凭证才能装」，中间只需要一枚票据：

- **签发**：`K7QM-3XPD-9RTW` 形态。分组不是装饰 —— 这张码要印在贴纸上、抄在本子里、
  在教室机前手敲，整串连着敲必错，分组之后一个错只毁一组。字符集剔掉了 `0/O/1/I`。
- **状态现算**：`active / expired / usedup / revoked`，不存 `status` 字段。
  存了就会出现「过了零点但还写着 active」的自相矛盾。
- **核销落在签发方**：凭证的单次性只有签发方记账才成立。同一个 uid 重复装机
  **不重复扣次数**（重装系统是常态），换一台机器才扣。
- **作废不删条目**：删了就没法回答「这台机器当初是用哪张纸装的」。
- **装机信封**：`join_payload()` 把云端地址 + 设备令牌打成一份，教室机拿一份就能装。
  代价是信封等同钥匙 —— 别放公共盘、别进代码仓库。

---

## 白板包（`python tools/build.py --blank`）

同一个组装器，多一个开关，产出的是**一套能自己搭起来的系统**而不是我们的实例。
差别只有四处，每处都有理由：

| 剥掉什么 | 为什么 |
|---|---|
| `app/docs/`（内部文档） | 那里面是我方的拓扑、域名、事故记录 |
| 我方 OTA 历史（`ota-builds.json` 与 `ota*.json` 的内容） | 照抄会让别人的被控端自动更新到**我们的**发行版 |
| 装机脚本里的我方域名（替换为占位符） | 否则别人照抄一份就把设备接到我们这套云端上 |
| 外部广播站默认地址（`voicehub-sources.js`） | 不换则别人的点歌请求默认打到我们的服务上 |

`app/src/` 仍然随包 —— Node 直接跑源码，没有可剥离的编译产物。
所谓「不开源我们的数据与包体」，指的是 `data/`、`assets/pkg/` 里的安装包、
以及 `ota-builds.json` 这类运行期数据，不是运行代码本身。

白板包的存在性由自检守着（`tools/verify.py` 会断言这四样「不该有的东西」确实没有）。

---

## 桌面控制台（`desktop/`）

用项目里已有的 `Stelarith-viewer-qt/qml/pages/home/arc` QML 移植层搭的独立 Qt 窗口，
详见 [`desktop/README.md`](desktop/README.md)。三种控制台（网页 / CLI / 桌面）
读同一份 `supercloud/snapshot.py`，不会互相打架。

```bash
# 先按 desktop/README.md 构建出 desktop/build/stelarith-console.exe
python tools/build.py --blank --with-desktop --zip --name stelarith-supercloud-blank
```

不加 `--with-desktop` 就不带桌面端（默认），加了才检查并拷入。
`verify.py` 会真起一次桌面控制台做**逐页离屏自检**（9 个页面全实例化，含按 `arc/README.md §0.2` 接入的完整 `ArcAdminApp` 后台）并断言 `rootObjects=1`；`config-apply` / `tokens-regen` 的 CLI 契约也有断言覆盖。

## 配置：`config/supercloud.json`

只有一个文件，改完点"应用"即可，**不用碰源码**。

### 网络（域名与端口都在这里）

```json
"network": {
  "bindHost": "0.0.0.0",        // 本机监听哪个地址
  "bindPort": 8788,             // 主端口
  "publicBase": "",             // 别人访问你用的地址（留空 = 不出装机包）
  "behindProxy": false          // 在 nginx / 隧道后面时置 true
}
```

**`bindHost` 和 `publicBase` 是两件事，分开填。**
本机监听 `0.0.0.0:8788`、对外是 `https://cloud.xx.edu.cn`（反代到 8788），
这是最常见的组合；把两者混成一个字段，反代场景必然出错。

`publicBase` 留空时**装机包会拒绝生成**。这是刻意的：
生成一个指向错误地址的装机包，比不生成更糟。

### 端口一览

| 端口 | 用途 | 配置项 |
|---|---|---|
| 8788 | 云端主服务（HTTP + WebSocket） | `network.bindPort` |
| 8789 | UDP 闪传中继 | `relay.udpPort` |
| 8790 | TCP 闪传中继 | `relay.tcpPort` |
| 8798 | 控制台 | `console.port` |

四个端口**不能撞**，`doctor` 会查。

### 令牌（四把，互不复用）

| 键 | 填到哪 |
|---|---|
| `deviceToken` | 教室端 `agent.env` 的 `STE_QT_WS_TOKEN` |
| `adminToken` | 管理端桌面程序；控制台手敲登录 |
| `ticketSecret` | 站点 `.env` 与云端必须**完全相同**；同时是备份加密口令 |
| `consoleToken` | 本控制台登录 |

初始化时自动生成。换设备令牌 = 所有教室机要重新下发，**别随手点**。

### 备份

```json
"backup": {
  "encrypt": true,
  "keep": 30,
  "intervalMinutes": 360,
  "remoteDir": ""              // 另一块盘 / 网络共享；留空 = 只留本地
}
```

加密用 `ticketSecret` 作口令，scrypt + AES-256-GCM，产物是 `.vault` 文件。

**`remoteDir` 指到另一块物理盘就够了**，不必上对象存储。
除非整机报废要让备份活着，否则本地副本 + 保留策略已经覆盖日常误删与盘坏。

---

## TLS 怎么配

三种情况，选一种：

1. **有域名 + 有反代（推荐）** —— nginx / Caddy 终结 TLS，
   `network.publicBase` 填 `https://...`，`tls.enabled=false`。
   本包不处理证书。
2. **直连 + 自带证书** —— `tls.enabled=true`、`tls.mode="files"`、
   填 `certFile` / `keyFile`。
3. **纯内网 HTTP** —— `publicBase` 填 `http://192.168.x.x:8788`。
   能用，但令牌会明文过网线，只适合完全隔离的内网。

---

## 目录布局

```
Stelarith-supercloud/
├─ runtime/          node.exe + python/     （随包，只读）
├─ app/              云端源码 + ws          （随包，只读）
├─ console/          console.html           （随包，只读）
├─ launcher/         *.vbs                  （随包，可改）
├─ config/           配置与令牌             ← 你改这里
├─ data/             数据库与流水           ← 天天长
├─ logs/             服务/控制台/备份日志
├─ backups/          备份产物
└─ certs/            自备证书放这里
```

**只有 `config/ data/ logs/ backups/ certs/` 会变。**
升级时替换 `runtime/ app/ console/ supercloud/`，这五个目录别动。

---

## 升级

1. 停云端（控制台点"停止"，或 `python supercloud.py stop`）
2. 备份一次（控制台点"立即备份"）
3. 解压新版覆盖 `runtime/ app/ console/ supercloud/ supercloud.py`
4. 起控制台 → 点"重启云端" → 点"健康探测"

配置与数据不动，所以升级不会丢令牌、不会丢班级。

---

## 边界（如实写在这里，不藏在代码注释里）

- **只做了单机**。多机高可用没有：连接注册表在进程内存里，第二个实例会抢端口。
- **控制台默认只听 127.0.0.1**。要从别的机器开，改 `console.bindHost`，
  但改完就没有任何传输加密 —— 请只在可信内网这么做。
- **不处理反向代理的证书**，也不自动续期。证书是运维的事。
- **不带安装包（.exe）**。云端源码在 `app/`，但 1GB 的历史安装包不带，
  需要发布新版本时从现役实例的 `assets/pkg/` 取。
- **`ticketSecret` 身兼两职**（票据签名 + 备份口令）。这是简化，
  代价是换密钥会让旧备份解不开。要分离得再加一个配置项。
- **凭证核销不防并发**。两个人同时用同一张一次性凭证装机，理论上都能通过。
  真教室场景（一台一台装）不会撞上；要防就得给记账加锁，那是另一个量级。
- **白板包只在构建机上验过**。没有在"干净的 Windows（无 Node 无 Python）"上
  真装一份 —— 这是最该补的一条验证。
- **桌面控制台只在构建机上验过**：干净 Windows（无 Qt / 无 MSVC 运行库）没真装一份；GPU 后端下 `PrintWindow` 抓窗口是白屏（抓图手段限制，不是渲染失败），软件后端实拍完整。
- **凭证库是明文 JSON**（`config/enrollment.json`）。它记的是"发给了谁"，
  不是密码；但拿到文件就能看到所有还没用掉的码，所以别把 config/ 共享出去。

---

## 排障

| 现象 | 先看 | 多半是 |
|---|---|---|
| 双击没反应 | `launcher/体检.vbs` | 缺 runtime/node.exe，或杀软拦了 |
| 控制台打不开 | `logs/console.log` | 8798 被占，改 `console.port` |
| 页面能开但云端连不上 | 控制台"健康探测" | 端口没监听，或 `bindHost` 写成 127.0.0.1 还从外部访问 |
| 教室机连不上 | 令牌对不对 | 教室端 `STE_QT_WS_TOKEN` ≠ `deviceToken` |
| 装机包生成失败 | `network.publicBase` | 没填对外地址（刻意 fail-closed） |
| 备份失败 | `logs/backup.log` | 磁盘满，或 `remoteDir` 不可写 |

---

## 开发

```bash
python tools/build.py                      # 组装到 dist/stelarith-supercloud/
python tools/build.py --zip                # 同时压 zip
python tools/build.py --skip-python        # 不带 Python（体积小一半）
python tools/build.py --blank --with-desktop --zip   # 白板包 + 桌面控制台
```

组装只拷白名单：`Stelarith-cloud/src` 与 `docs`、`package.json`、`README`、
`assets/provision`、`ota*.json`。**不带**他线未提交的 WIP、
不带 1GB 安装包、不带数据库与日志。
