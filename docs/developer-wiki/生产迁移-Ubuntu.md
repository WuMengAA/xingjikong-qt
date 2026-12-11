# 生产云端迁移：147 新加坡 → 本地 Ubuntu

> 2026-12-12 执行。原因：147.139.166.233 于 2026-12-22 到期。

## 结果

线上云已跑在 `192.168.1.200`（Ubuntu），147 上的 `stelarith-cloud` 已停止。
设备、手机端、门户全部指向新后端，不需要改任何客户端配置。

## 架构变化

| | 迁移前 | 迁移后 |
|---|---|---|
| `control.245959623.xyz` | n7 隧道（9d95ef14）→ 147:8788 | stel-site 隧道（55749455）→ Ubuntu:8788 |
| `server.245959623.xyz` | 同上 | 同上 |
| `xingjikong.245959623.xyz` | stel-site → Ubuntu:8101 | 不变 |
| portal 转发云端 | `ws://147.139.166.233:8788` | `ws://127.0.0.1:8788` |
| OTA 包地址 | `https://control.../assets/pkg/` | `https://xingjikong.../assets/pkg/`（portal 同域反代） |

DNS 切换用的是 `cloudflared tunnel route dns --overwrite-dns 55749455... <hostname>`，凭 `C:\Users\Administrator\.cloudflared\cert.pem`（账号级证书，含 DNS 编辑权限）。

## 数据同步

147 → Ubuntu，路径 `~/stelarith-cloud-ubuntu`（旧目录备份为 `.bak-20261212`）：

- 14 个 SQLite（`sqlite3 .backup` 热快照，不是直接拷 WAL）
- 15 个 JSON（ota-builds / ota / plugins / patches / tenants 等）
- 整个 `src/`
- `.env`（1089 B，21 键）。其中 `CLOUD_EVENTS_FILE` 的 `/home/admin/...` 已改为 `/home/wumengaa/...`

- **未同步**：`assets/` 只放了 `stelarith-agent-hotfix-0.7.5-release.exe`（9,634,799 B，sha256 `6574245f...`）作本地兜底。
  正式分发走 GitHub（见「遗留」第 1 条），Ubuntu 不再承担历史包仓库。

## 两个服务

```bash
systemctl status stel-cloud-ubuntu   # node --env-file=.env src/index.js，8788
systemctl status stel-tunnel-ubuntu  # cloudflared --config ~/.cloudflared/config.yml
```

隧道 `~/.cloudflared/config.yml` 新增两条 ingress（catch-all 之前）：
`control → 127.0.0.1:8788`、`server → 127.0.0.1:8788`。

## 验证（2026-12-12 01:5x）

- `class_xlzx_2028_07` 自动重连到新云端：`通过会话票接入`，`online=true`，`version=0.7.5-release`
- Ubuntu 直发指令 `web_policy_get` → `state:sent`，回执正常
- 台账 `webPolicy` 摘要随真机状态更新
- `/api/ota/latest` → `0.7.5-release`，url 指向 xingjikong，sha256 正确
- 公网 `xingjikong` 下载 OTA 包：全量 9.6 MB / 17.7s / 543 KB/s
- 云端 devices 台账 11 台（147 原数据），在线 1 台（本机 test 身份 `class_xlzx_2028_07`）

## portal 反代 assets 的坑（已修）

`proxyCloudAsset` 原来用 `fetch` + `Readable.fromWeb(...).pipe(res)`，实测 60s 0 字节；
换 `http.request` + `pipe` 也挂。**真正的根因不在流式写法，而在启动方式**：

`start.sh` 用 `set -a; . .env; set +a` 注入环境变量，再 `node src/server.mjs`。
如果手工 `nohup node src/server.mjs` 起进程，`.env` 根本没加载，`CLOUD_API_BASE` 回落成
默认 `https://server.245959623.xyz`——公网请求被 CF 拦，反代自然卡死。

**改法**：`proxyCloudAsset` 改为全量 `arrayBuffer()` 缓冲（包最大 ~90MB，并发极低，可接受）；
**重启只走 `bash start.sh`，不要手工 `nohup node`**。

修复后实测（公网 `xingjikong`）：
- `Range bytes=0-1048575` → 206，1 MB，275 KB/s
- 全量 9,634,799 B → 200，17.7s，543 KB/s

## 发版流程（GitHub Release）

Release `v0.7.5-release` 已建，asset `stelarith-agent-hotfix-0.7.5-release.exe`（9,634,799 B，sha256 `6574245f...`）。

**下载**走用户自建镜像，`ota-builds.json` 的 `url` 已指过去：

```
https://gh.245959623.xyz/WuMengAA/xingjikong-qt/releases/download/v0.7.5-release/stelarith-agent-hotfix-0.7.5-release.exe
```

实测 9.6 MB 全量 3.9 秒（2.44 MB/s）；`ghfast.top` 前缀 2.4 秒（3.99 MB/s）可作备选。

**上传别用 `git push`**：本地上行只有 12 KB/s，9.6 MB 传十几分钟还会断。
用 GitHub API：建 release `POST /repos/WuMengAA/xingjikong-qt/releases`，
传包 `POST https://uploads.github.com/repos/.../releases/<id>/assets?name=<file>`，
同一条网 7.2 秒传完（1.34 MB/s）。token 取自 Windows 凭据管理器
`GitHub - https://api.github.com/WuMengAA`。

## 遗留

1. **历史包**：GitHub 上目前只有 0.7.5。0.7.4 及更早按需补传（同样的 API 流程，每个 7 秒）。

2. **147 处置**：cloud 已停，机器 12-22 到期。到期前可直接关机，n7 隧道一并删除。

3. **147 处置**：cloud 已停，机器 12-22 到期。n7 隧道（9d95ef14）里仍有 `control/server → localhost:8788`
   的 ingress 规则，但 DNS 已不指向它，无流量。建议到期前把 n7 隧道也删掉，避免以后误接。

4. **voicehub 404**：`.env` 里 `STE_VOICEHUB_WRITE_BASE` 指向的服务在 Ubuntu 上没跑，
   日志每 30s 报拉取失败，不影响主链路。

## 回滚

```bash
# Ubuntu 侧
sudo systemctl stop stel-cloud-ubuntu
# 147 侧
ssh root@147.139.166.233 'systemctl start stelarith-cloud'
# DNS 切回 n7
cloudflared tunnel route dns --overwrite-dns 9d95ef14-54c4-4637-894b-0aa91ead6bf6 control.245959623.xyz
cloudflared tunnel route dns --overwrite-dns 9d95ef14-54c4-4637-894b-0aa91ead6bf6 server.245959623.xyz
```

注意：147 上的数据停留在 2026-12-12 01:18 的快照，回滚会丢这之后的状态变更。
