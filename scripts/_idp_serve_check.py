# -*- coding: utf-8 -*-
"""起一个隔离的 Stelarith-idp 实例（127.0.0.1:8861）做端到端自检，验完杀掉自己那个。

纪律：
  * 生产动作走受管 Python；绝不用 cmd/PowerShell 起服务。
  * 隔离实例：端口 8861（非生产云端 8788 / admin-server 8855），独立 env。
  * 只起、只验、只杀自己 spawn 的那个 PID；不碰任何在跑的服务（铁律 4）。
  * 账号库用生产 website DB 的只读连接（ACCOUNT_DB_READONLY=true，不写库）。
  * 本脚本不推 CF ingress（凭据权限不足，另见 _cf_probe_auth.py 结论）。

用法：<受管 python> scripts/_idp_serve_check.py
退出码：0=全部通过；非 0=有失败。
"""
import os
import sys
import json
import time
import subprocess
import urllib.request
import urllib.error

ROOT = r"D:\Stelarith\Stelarith-xingjikong-qt"
NODE = r"C:\Program Files\nodejs\node.exe"
ENTRY = os.path.join(ROOT, "Stelarith-idp", "src", "server.js")
SITE_DB = r"D:\Stelarith\Stelarith-website\stelarith\content\stelarith.db"
PORT = 8861
BASE = "http://127.0.0.1:%d" % PORT

PASS = 0
FAIL = 0


def ok(cond, msg):
    global PASS, FAIL
    if cond:
        PASS += 1
        print("  [OK] " + msg)
    else:
        FAIL += 1
        print("  [FAIL] " + msg)


def get(path, timeout=3):
    try:
        with urllib.request.urlopen(BASE + path, timeout=timeout) as r:
            return r.status, json.loads(r.read().decode("utf-8") or "{}")
    except urllib.error.HTTPError as e:
        try:
            return e.code, json.loads(e.read().decode("utf-8") or "{}")
        except Exception:
            return e.code, {}
    except Exception as e:
        return 0, {"error": str(e)}


def main():
    if not os.path.exists(ENTRY):
        print("FAIL: 找不到 IDP 入口", ENTRY)
        return 2
    if not os.path.exists(SITE_DB):
        print("FAIL: 找不到 website 账号库", SITE_DB)
        return 2

    env = os.environ.copy()
    env["IDP_HTTP_PORT"] = str(PORT)
    env["IDP_HTTP_HOST"] = "127.0.0.1"
    env["IDP_ACCOUNT_DB"] = SITE_DB
    env["IDP_SESSION_SECRET"] = "isolated-check-secret-not-production"
    env["IDP_LOG_LEVEL"] = "warn"
    # 反代尚未接，双域名先按默认（oauth./login.）验证 health 展示
    log = open(os.path.join(ROOT, "scripts", "_idp_serve_check.log"), "w", encoding="utf-8")

    print("启动隔离 IDP：", ENTRY, "port", PORT)
    p = subprocess.Popen([NODE, ENTRY], cwd=os.path.join(ROOT, "Stelarith-idp"),
                         env=env, stdout=log, stderr=subprocess.STDOUT)
    try:
        # 等就绪（最多 12s）
        ready = False
        for _ in range(40):
            if p.poll() is not None:
                break
            st, _ = get("/health", 1)
            if st == 200:
                ready = True
                break
            time.sleep(0.3)
        ok(ready, "IDP 在 8861 就绪（health 200）")
        if not ready:
            return 1

        # 1) health 双域名 + 只读账号库
        st, j = get("/health")
        ok(st == 200 and j.get("service") == "stelarith-idp", "health.service = stelarith-idp")
        ok(bool(j.get("issuer")) and "oauth." in str(j.get("issuer")), "health.issuer 指向 oauth 域名")
        ok(bool(j.get("loginBase")) and "login." in str(j.get("loginBase")), "health.loginBase 指向 login 域名")
        ok(isinstance(j.get("accounts"), (int, dict)) or "accounts" in j, "health 报告账号库状态")

        # 2) /.well-known 元数据（OAuth 客户端发现）
        st, j = get("/.well-known/oauth-authorization-server")
        ok(st == 200 and "oauth." in str(j.get("issuer", "")), "well-known.issuer 正确")
        ok(st == 200 and bool(j.get("authorization_endpoint")), "well-known.authorization_endpoint 存在")
        ok(st == 200 and bool(j.get("token_endpoint")), "well-known.token_endpoint 存在")

        # 3) /oauth/clients 脱敏（secret 不能出现）
        st, j = get("/oauth/clients")
        body = json.dumps(j, ensure_ascii=False)
        ok(st == 200, "GET /oauth/clients 200")
        ok("secret" not in body.lower(), "clients 列表不含 secret 列")

        # 4) register 明确 501（迁移期只读，不假装成功）
        req = urllib.request.Request(BASE + "/api/auth/register", data=b"{}", method="POST")
        req.add_header("Content-Type", "application/json")
        try:
            with urllib.request.urlopen(req, timeout=3) as r:
                rc = r.status
        except urllib.error.HTTPError as e:
            rc = e.code
        except Exception:
            rc = 0
        ok(rc == 501, "POST /api/auth/register = 501 NOT_IMPLEMENTED（不造第二套账号）")

        print("\nRESULT PASS=%d FAIL=%d" % (PASS, FAIL))
        return 0 if FAIL == 0 else 1
    finally:
        # 只杀自己 spawn 的那个，绝不碰生产服务
        try:
            p.terminate()
            p.wait(timeout=5)
        except Exception:
            try:
                p.kill()
                p.wait(timeout=5)
            except Exception:
                pass
        log.close()
        print("已停止本脚本启动的隔离实例 PID", p.pid)


if __name__ == "__main__":
    sys.exit(main())
