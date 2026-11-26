# Stelarith-cloud 云端部署（已实测 · 阿里云轻量 雅加达）

**状态：已上线并验证（2026-11-26）**
实测机器：阿里云轻量 2vCPU/1GB/30GB，Ubuntu 22.04，IP `147.139.166.233`，域名 `server.245959623.xyz`。

## 实测结果（本机公网实跑，非推演）

| 检查项 | 结果 |
|---|---|
| `http://server.245959623.xyz/health` | 200 `{"ok":true,"service":"stelarith-cloud"}` |
| `https://server.245959623.xyz/health` | 200（自签证书，CF 灰云直连） |
| `/ws/agent` 升级握手 | **101** |
| `/ws/viewer` 升级握手 | **101** |
| 经 nginx(80) 转发 WS | **101** |
| 设备注册（register+token） | 收到 `registration-ok`，下发 `latestVersion 0.6.75` + OTA 地址 |
| `/api/devices` 带 viewer token | 200，`count:1` 能看到刚注册的探测设备 |
| 无 token 访问 | 401（鉴权生效） |
| systemd | `enabled` + `active`，重启自恢复 |
| Node 进程内存 | 64 MB（1GB 机器余量充足） |
| swap | 1 GB，已写入 /etc/fstab |

## 一键部署（仓库内脚本）

```bash
# 1) Node 22（云端用了 node:sqlite，Node 20 会报 ERR_UNKNOWN_BUILTIN_MODULE）
curl -fsSL https://deb.nodesource.com/setup_22.x | sudo -E bash -
sudo apt-get install -y nodejs

# 2) 拉源码（GitHub cloud 分支）
git clone --depth 1 -b cloud https://github.com/WuMengAA/xingjikong-qt.git ~/stelarith-cloud-src
cd ~/stelarith-cloud-src && npm install --omit=dev

# 3) 写 .env（关键项见下）

# 4) 一键收尾：systemd 自启 + nginx 80/443→8788 + 健康检查
sudo bash scripts/server-setup.sh
```

## 关键配置

- `CLOUD_WS_HOST=0.0.0.0`（云机必须，填 127.0.0.1 外部连不上）
- `CLOUD_WS_TOKEN`：与客户端一致。**当前仍是 20 字符旧值，建议轮换为 `openssl rand -hex 32`**
- `CLOUD_PUBLIC_BASE`：`https://control.245959623.xyz`
- `CLOUD_WS_PORT=8788`（nginx 前面挡 80/443）

## 为什么需要 nginx

Cloudflare 橙云只回源 80/443/8080/8443，**不回源 8788**。原方案直接暴露 8788 只能走灰云。
nginx 把 80/443 转发到 127.0.0.1:8788，因此橙云、灰云两种模式都能工作，WS 也透传
（`proxy_set_header Upgrade/Connection`）。

## 已知噪音（不影响功能）

`journalctl -u stelarith-cloud` 每 30 秒一条 `[voicehub] 拉取失败：HTTP 404`。
根因：`src/voicehub-bridge.js` 轮询外部 `https://voicehub.245959623.xyz/api/music/broadcast`，
该站点整体 404（已下线）。云端会「保留上一次状态」继续工作。
处置：要么在 `.env` 配 `VOICEHUB_BASE_URL` 指向新的 VoiceHub，要么等桥接功能随平台重建。

## 回滚

```bash
sudo systemctl stop stelarith-cloud && sudo systemctl disable stelarith-cloud
sudo rm /etc/systemd/system/stelarith-cloud.service /etc/nginx/sites-enabled/stelarith-cloud
sudo systemctl reload nginx
```
源码与 .env 保留，随时可重新 enable。

## 未验证

- 真实教室机（生产被控端）连这台新云端的完整链路；本次只用 node ws 客户端做了协议级注册验证。
- iOS/Android 管理端接新域名。
- 长期稳定性（连续运行压测、断线重连风暴）。
