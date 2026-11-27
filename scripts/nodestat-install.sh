#!/bin/sh
# 星集控 · 服务器采样服务安装（Ubuntu 22.04）
set -e

g++ -O2 -o /usr/local/bin/nodestat /root/nodestat.cpp

cat > /etc/systemd/system/stelarith-nodestat.service <<'UNIT'
[Unit]
Description=Stelarith node stat sampler (CPU / mem / disk / net, 60s)
After=network.target

[Service]
Type=simple
ExecStart=/usr/local/bin/nodestat 60
Restart=always
RestartSec=5
Nice=10
IOSchedulingClass=idle
StandardOutput=journal
StandardError=journal

[Install]
WantedBy=multi-user.target
UNIT

systemctl daemon-reload
systemctl enable stelarith-nodestat >/dev/null 2>&1
systemctl restart stelarith-nodestat
sleep 4

echo "enabled=$(systemctl is-enabled stelarith-nodestat)"
echo "active=$(systemctl is-active stelarith-nodestat)"
echo "rss=$(ps -o rss= -C nodestat | head -1)"
echo "--- journal ---"
journalctl -u stelarith-nodestat -n 2 --output=cat --no-pager
