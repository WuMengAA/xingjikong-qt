"""遗留令牌救援闸开关（2026-11-27）

用途：早年装的机器 agent.env 写死内置开发令牌，令牌轮换后永远连不上，只能靠"旧令牌受限放行"救。
本脚本把开/关这件事收敛成一条命令，避免手改 .env 漏备份、漏重启、开着闸忘了关。

用法（本机跑，受管 Python）：
  python scripts/toggle-legacy-rescue.py --status
  python scripts/toggle-legacy-rescue.py --on --uids DESKTOP-I15OM55,我是刚子我牛逼 --token dev-cloud-token
  python scripts/toggle-legacy-rescue.py --off

纪律：
  · 设备关机时不要开闸（开着也没人连，只扩大暴露面）；
  · uid 白名单只放要救的那几台，不许通配；
  · 修好令牌后立刻 --off，别让公开旧令牌长期挂着。
"""
import argparse
import sys
import time

import paramiko

HOST = "147.139.166.233"
REMOTE = "/home/admin/stelarith-cloud-src"
ENV_PATH = f"{REMOTE}/.env"
KEY_DEFAULT = r"D:\Download\aliyun001.pem"
KEY_ALIASES = "CLOUD_WS_TOKEN_ALIASES"
KEY_UIDS = "CLOUD_WS_TOKEN_ALIAS_UIDS"


def connect(key):
    pkey = paramiko.RSAKey.from_private_key_file(key)
    c = paramiko.SSHClient()
    c.set_missing_host_key_policy(paramiko.AutoAddPolicy())
    c.connect(HOST, 22, "root", pkey=pkey, timeout=25, allow_agent=False, look_for_keys=False)
    return c


def run(c, cmd, timeout=120):
    _, out, err = c.exec_command(cmd, timeout=timeout)
    return out.channel.recv_exit_status(), out.read().decode("utf-8", "replace").strip(), err.read().decode("utf-8", "replace").strip()


def read_env(sftp):
    with sftp.open(ENV_PATH, "r") as f:
        return f.read().decode("utf-8", "replace")


def write_env(c, sftp, text):
    ts = time.strftime("%Y%m%d-%H%M%S")
    code, out, _ = run(c, f"cp -a {ENV_PATH} {ENV_PATH}.bak-rescue-{ts} && chown admin:admin {ENV_PATH}.bak-rescue-{ts}")
    if code != 0:
        raise SystemExit(f"备份 .env 失败：{out}")
    with sftp.open(ENV_PATH, "w") as f:
        f.write(text)
    run(c, f"chown admin:admin {ENV_PATH}")
    return ts


def strip_keys(text):
    lines = [ln for ln in text.splitlines() if not ln.strip().startswith(f"{KEY_ALIASES}=") and not ln.strip().startswith(f"{KEY_UIDS}=")]
    return "\n".join(lines).rstrip("\n") + "\n"


def apply_keys(text, aliases, uids):
    body = strip_keys(text)
    body += f"{KEY_ALIASES}={aliases}\n"
    body += f"{KEY_UIDS}={uids}\n"
    return body


def restart_and_report(c):
    code, out, err = run(c, "systemctl restart stelarith-cloud && sleep 4 && systemctl is-active stelarith-cloud", timeout=90)
    print(f"[restart] exit={code} state={out}")
    code, out, _ = run(c, "journalctl -u stelarith-cloud --since '90 seconds ago' --no-pager | grep -E '救援闸|云端监听' | tail -4", timeout=60)
    print(out or "（日志里没有救援闸相关行 = 闸关）")
    code, out, _ = run(c, "curl -s --max-time 8 localhost:8788/health")
    print(f"[health] {out}")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--status", action="store_true")
    ap.add_argument("--on", action="store_true")
    ap.add_argument("--off", action="store_true")
    ap.add_argument("--uids", default="")
    ap.add_argument("--token", default="dev-cloud-token")
    ap.add_argument("--key", default=KEY_DEFAULT)
    args = ap.parse_args()

    if not (args.status or args.on or args.off):
        ap.error("必须指定 --status / --on / --off 之一")

    c = connect(args.key)
    try:
        sftp = c.open_sftp()
        env = read_env(sftp)

        if args.status:
            cur_alias = next((ln for ln in env.splitlines() if ln.startswith(f"{KEY_ALIASES}=")), "（未配置 = 闸关）")
            cur_uids = next((ln for ln in env.splitlines() if ln.startswith(f"{KEY_UIDS}=")), "（未配置 = 闸关）")
            print(f"{cur_alias}\n{cur_uids}")
            code, out, _ = run(c, "journalctl -u stelarith-cloud --since '30 minutes ago' --no-pager | grep -c '遗留令牌登录' || true")
            print(f"近 30 分钟遗留令牌登录次数: {out}")
            return

        if args.on:
            if not args.uids.strip():
                sys.exit("--on 必须给 --uids（逗号分隔，精确匹配，不许通配）")
            uids = ",".join(u.strip() for u in args.uids.split(",") if u.strip())
            ts = write_env(c, sftp, apply_keys(env, args.token.strip(), uids))
            print(f"[on] 已写入两键（备份 .env.bak-rescue-{ts}）uid={uids} token={args.token.strip()}")
            restart_and_report(c)
            print("⚠ 用完立刻 --off；旧令牌是公开值，开着就是敞口。")
            return

        if args.off:
            ts = write_env(c, sftp, strip_keys(env))
            print(f"[off] 已移除两键（备份 .env.bak-rescue-{ts}）")
            restart_and_report(c)
            return
    finally:
        c.close()


main()
