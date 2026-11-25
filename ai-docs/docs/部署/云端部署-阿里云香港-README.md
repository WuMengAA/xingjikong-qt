# Stelarith-cloud 部署包（阿里云轻量 · 香港 · 1GB）

目标：只跑 Stelarith-cloud 云端中转（8788），不跑站点/PG。
香港地域免备案，现有域名可直接解析过来。

## 机器前置（必做）

1. 镜像选 **Ubuntu 22.04 LTS**（不要用 Node.js 14 应用镜像，已 EOL）
2. 安全组只放行：22（SSH，建议改高端口）、8788（云端）
3. 1GB 内存够跑云端单服务；开 512MB swap 兜底

## 三步部署

```bash
# 1) 装 Node 20 LTS（受管安装，不用 EOL 镜像自带的 14）
curl -fsSL https://deb.nodesource.com/setup_20.x | sudo -E bash -
sudo apt-get install -y nodejs

# 2) 上传本目录 + Stelarith-cloud 源码到 /opt/stelarith-cloud
sudo mkdir -p /opt/stelarith-cloud
# 3) 按 env.example 填 .env（重点：CLOUD_WS_TOKEN 用强随机）
sudo cp .env.example /opt/stelarith-cloud/.env
sudo nano /opt/stelarith-cloud/.env

# 4) 装 systemd 服务
sudo cp stelarith-cloud.service /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now stelarith-cloud

# 5) 验证
curl http://127.0.0.1:8788/health     # 200
sudo journalctl -u stelarith-cloud -f
```

## 关键配置

- `CLOUD_WS_TOKEN`：必须和客户端一致；用 `openssl rand -hex 32` 生成
- `CLOUD_PUBLIC_BASE`：填公网域名（如 `https://control.245959623.xyz`）
- `CLOUD_WS_HOST`：`0.0.0.0`（容器/云机必须，不能填 127.0.0.1）

## 回滚

```bash
sudo systemctl stop stelarith-cloud
sudo systemctl disable stelarith-cloud
sudo rm /etc/systemd/system/stelarith-cloud.service
```
源码与 .env 保留，随时可重新 enable。

## 未验证

本包是按现有 `.env.example` 和合并方案 C 写的，未在真实阿里云机器上跑过。
首次部署后请按上面第 5 步实测 /health 与设备接入。
