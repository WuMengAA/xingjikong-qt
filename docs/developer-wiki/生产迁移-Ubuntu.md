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

**未同步**：`assets/` 只搬了 `stelarith-agent-hotfix-0.7.5-release.exe`（9,634,799 B，sha256 `6574245f...`）。
原因：147 出网被限 ~14 KB/s，1.7G 要 30 小时；当前 OTA 只发 0.7.5，其余旧包按需再取。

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
- 云端 devices 台账 11 台（147 原数据）

## 遗留

1. **CF Managed Challenge 挡 HTTP API 与 OTA 下载**
   `control` / `server` / `xingjikong` 的 `/api/*`、`/assets/*` 从公网访问返回 CF 挑战页（403），
   但 **WebSocket 不受影响**（设备 WS 正常连）。这是 zone 级 WAF/Bot 策略，迁移前就存在。
   需在 CF 后台放开：
   - Security → Bots → 关闭 Bot Fight Mode，或
   - Security → WAF → 为 `/api/*`、`/assets/*` 加 Skip 规则（或把 Security Level 降为 Medium）

2. **assets 历史包未搬**（见上）。若要让老设备回滚到旧版，需另取。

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
