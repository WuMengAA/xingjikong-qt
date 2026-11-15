#!/usr/bin/env python3
"""一体化运行包自检：在**已组装**的 dist 目录上真起真验。

跑法（在包根）：
    python tools/verify.py                 # 用包内 runtime
    python tools/verify.py --dir <另一个包>  # 验已拷到别处的包

为什么必须"真起"：本仓库踩过「进程 online 但从不 listen」的坑，
静态检查全绿也说明不了服务能用。所以这里全部走真 HTTP。
"""

import argparse
import json
import os
import shutil
import socket
import subprocess
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path

PASS = 0
FAILS = []


def ok(name, cond, extra=""):
    global PASS
    if cond:
        PASS += 1
        print("  PASS " + name)
    else:
        FAILS.append(name + (" | " + str(extra)[:200] if extra else ""))
        print("  FAIL " + name + (" | " + str(extra)[:200] if extra else ""))


def port_open(port, host="127.0.0.1", timeout=0.6):
    s = socket.socket()
    s.settimeout(timeout)
    try:
        return s.connect_ex((host, port)) == 0
    finally:
        s.close()


def wait_port(port, timeout=45):
    t0 = time.time()
    while time.time() - t0 < timeout:
        if port_open(port):
            return True
        time.sleep(0.4)
    return False


def http(port, path, token=None, method="GET", body=None, timeout=12):
    url = "http://127.0.0.1:%d%s" % (port, path)
    data = json.dumps(body).encode("utf-8") if body is not None else None
    req = urllib.request.Request(url, data=data, method=method)
    if token:
        req.add_header("x-console-token", token)
    if data:
        req.add_header("content-type", "application/json")
    try:
        with urllib.request.urlopen(req, timeout=timeout) as r:
            raw = r.read()
            try:
                return r.status, json.loads(raw.decode("utf-8", "replace"))
            except Exception:
                return r.status, {"_bytes": len(raw)}
    except urllib.error.HTTPError as e:
        raw = e.read()
        try:
            return e.code, json.loads(raw.decode("utf-8", "replace"))
        except Exception:
            return e.code, {"_bytes": len(raw)}
    except Exception as e:
        return 0, {"error": str(e)}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--dir", default="", help="要验证的包目录（默认 dist/stelarith-supercloud）")
    ap.add_argument("--port", type=int, default=0, help="云端端口（默认从配置读）")
    args = ap.parse_args()

    here = Path(__file__).resolve().parent.parent
    pkg = Path(args.dir) if args.dir else (here / "dist" / "stelarith-supercloud")
    print("[verify] 目标包：%s" % pkg)
    if not pkg.exists():
        print("包目录不存在。先跑：python tools/build.py --zip")
        return 2

    py = pkg / "runtime" / "python" / "python.exe"
    node = pkg / "runtime" / "node.exe"
    cli = pkg / "supercloud.py"
    ok("包内 Python 运行时", py.exists(), str(py))
    ok("包内 node.exe", node.exists(), str(node))
    ok("包内 supercloud.py", cli.exists())
    ok("包内控制台页", (pkg / "console" / "console.html").exists())
    ok("包内云端源码", (pkg / "app" / "src" / "index.js").exists())
    ok("包内 ws 依赖", (pkg / "app" / "node_modules" / "ws" / "package.json").exists())
    ok("包内备份加密工具", (pkg / "app" / "scripts" / "backup-vault.mjs").exists())
    if FAILS:
        return 1

    env = dict(os.environ)
    env["PYTHONIOENCODING"] = "utf-8"

    def run(argv, timeout=300):
        q = subprocess.run(argv, capture_output=True, env=env, timeout=timeout, cwd=str(pkg))
        return q.returncode, (q.stdout or b"").decode("utf-8", "replace"), (q.stderr or b"").decode("utf-8", "replace")

    rc, out, err = run([str(py), str(cli), "init", "--public-base", "http://127.0.0.1:18099", "--port", "18099"])
    ok("init 成功", rc == 0, (out + err)[-300:])

    cfg = json.loads((pkg / "config" / "supercloud.json").read_text(encoding="utf-8"))
    console_tok = cfg["tokens"]["consoleToken"]
    ok("四把令牌都已生成", all(cfg["tokens"].get(k) for k in ("deviceToken", "adminToken", "ticketSecret", "consoleToken")))

    rc, out, err = run([str(py), str(cli), "doctor"])
    ok("doctor 全绿", rc == 0, [l for l in out.splitlines() if "✗" in l][:3])

    rc, out, err = run([str(py), str(cli), "start"])
    ok("start 成功", rc == 0, out.strip()[:200])
    ok("云端端口监听", wait_port(18099))

    rc, out, err = run([str(py), str(cli), "probe"])
    ok("probe 全绿", rc == 0, out[-300:])

    # 控制台：起、访问、鉴权、备份
    clog = (pkg / "logs" / "console-stdout.log").open("w", encoding="utf-8")
    proc = subprocess.Popen([str(py), str(cli), "serve"], cwd=str(pkg), env=env,
                            stdout=clog, stderr=clog)
    try:
        ok("控制台端口监听", wait_port(8798))
        s, _ = http(8798, "/")
        ok("控制台首页可访问", s == 200, s)
        s, _ = http(8798, "/api/super/status")
        ok("无令牌访问状态被拒（401）", s == 401, s)
        s, b = http(8798, "/api/super/status", console_tok)
        ok("带令牌读状态 200", s == 200 and b.get("ok") is True, s)
        s, b = http(8798, "/api/super/doctor", console_tok)
        ok("控制台体检接口 200", s == 200, s)
        s, b = http(8798, "/api/super/probe", console_tok)
        ok("控制台探测接口 ok=true", s == 200 and b.get("ok") is True, b)
        s, b = http(8798, "/api/super/config", console_tok)
        masked = (b.get("config") or {}).get("tokens", {}).get("deviceToken", "")
        ok("配置接口对令牌打码", "•" in masked, masked)
        s, _ = http(8798, "/api/super/action", None, "POST", {"action": "stop"})
        ok("未授权写操作被拒（401）", s == 401, s)
        s, b = http(8798, "/api/super/action", console_tok, "POST", {"action": "backup"})
        ok("控制台触发备份成功", s == 200 and b.get("ok") is True, b.get("message"))
    finally:
        proc.terminate()
        try:
            proc.wait(timeout=15)
        except subprocess.TimeoutExpired:
            proc.kill()
        clog.close()

    vaults = sorted((pkg / "backups").glob("vault-*.vault"))
    ok("备份产物是加密 .vault", len(vaults) > 0, [p.name for p in (pkg / "backups").glob("*")][:5])
    if vaults:
        out_dir = pkg / "_verify_restore"
        shutil.rmtree(out_dir, ignore_errors=True)
        env2 = dict(env)
        env2["BACKUP_VAULT_KEY"] = cfg["tokens"]["ticketSecret"]
        q = subprocess.run([str(node), str(pkg / "app" / "scripts" / "backup-vault.mjs"),
                            "--decrypt", "--vault", str(vaults[-1]), "--out", str(out_dir)],
                           capture_output=True, env=env2, timeout=300)
        ok("备份可用正确口令解开", q.returncode == 0, (q.stderr or b"").decode("utf-8", "replace")[-200:])
        restored = [p.name for p in out_dir.rglob("*") if p.is_file()] if out_dir.exists() else []
        ok("解开后含数据库文件", any(n.endswith(".db") for n in restored), restored[:6])
        bad = pkg / "_verify_bad"
        shutil.rmtree(bad, ignore_errors=True)
        env3 = dict(env)
        env3["BACKUP_VAULT_KEY"] = "definitely-wrong-key"
        q2 = subprocess.run([str(node), str(pkg / "app" / "scripts" / "backup-vault.mjs"),
                             "--decrypt", "--vault", str(vaults[-1]), "--out", str(bad)],
                            capture_output=True, env=env3, timeout=300)
        ok("错口令解不开（非 0 退出）", q2.returncode != 0, q2.returncode)
        shutil.rmtree(out_dir, ignore_errors=True)
        shutil.rmtree(bad, ignore_errors=True)

    # 数据落位检查：可写数据必须在 data/，不在 app/
    ok("库文件落在 data/", (pkg / "data" / "class-room.db").exists())
    ok("app/ 下没有运行期数据库", not any((pkg / "app").glob("*.db")))
    ok("user-claims 落在 data/", not (pkg / "app" / "user-claims.json").exists())

    rc, out, err = run([str(py), str(cli), "stop"])
    ok("stop 成功", rc == 0, out.strip()[:120])
    time.sleep(1.0)
    ok("停止后端口释放", not port_open(18099))

    print("")
    print("VERIFY PASS %d / FAIL %d" % (PASS, len(FAILS)))
    for f in FAILS:
        print("VERIFY_FAIL " + f)
    return 1 if FAILS else 0


if __name__ == "__main__":
    raise SystemExit(main())
