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
```

`doctor` 是最该先跑的一条：它把"双击没反应"翻译成一张清单。

---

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
```

组装只拷白名单：`Stelarith-cloud/src` 与 `docs`、`package.json`、`README`、
`assets/provision`、`ota*.json`。**不带**他线未提交的 WIP、
不带 1GB 安装包、不带数据库与日志。
