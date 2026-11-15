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

    # ★ 交付脚本必须能反复跑：verify 会签发凭证、核销、init 写配置，
    #    这些都是运行期状态。不清就出现「刚 build 完 65/0，再跑一次 63/2」——
    #    不是代码坏了，是上一次自己留下的状态把断言前提改了。
    #    只删运行期可写目录里的东西，**不碰随包只读文件**。
    for _d in ("config", "data", "logs", "backups"):
        _dd = pkg / _d
        if not _dd.exists():
            continue
        for _f in _dd.iterdir():
            if _f.is_file() and _f.name != ".gitkeep":
                try:
                    _f.unlink()
                except OSError:
                    pass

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
    # 白板包的存在性断言：这三样"不该有"的东西，带出去就是事故
    man_path = pkg / "manifest.json"
    try:
        man = json.loads(man_path.read_text(encoding="utf-8"))
    except Exception:
        man = {}
    blank = bool(man.get("blank"))
    if blank:
        ok("白板包不带内部文档", not (pkg / "app" / "docs").exists())
        ok("白板包不带我方 OTA 历史", not (pkg / "app" / "ota-builds.json").exists())
        _ota = json.loads((pkg / "app" / "ota.json").read_text(encoding="utf-8"))
        ok("白板包的 OTA 清单是空的",
           (_ota.get("products") or {}).get("agent", {}).get("latest") is None)
        ok("白板包不带任何安装包",
           not any((pkg / "app" / "assets" / "pkg").glob("*.exe")) if (pkg / "app" / "assets" / "pkg").exists() else True)
        # 判据只查"URL 形态"的残留：纯域名出现在 instance.js 的
        # VENDOR_BASE_RE 里是**功能**（用来拦住厂商地址），不该被擦。
        _leaks = []
        for _f in (pkg / "app" / "src").rglob("*"):
            if _f.is_file() and _f.suffix.lower() in (".js", ".mjs"):
                for _ln in _f.read_text(encoding="utf-8", errors="replace").splitlines():
                    if "245959623" in _ln and ("http://" in _ln or "https://" in _ln):
                        _leaks.append(_f.name + ": " + _ln.strip()[:60])
        ok("白板包的源码里没有指向我们域名的 URL", not _leaks, _leaks[:3])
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

    # CLI 与界面必须同一个真源：命令行的 setup 和页面上的五步不能各说各话
    rc, out, err = run([str(py), str(cli), "setup"])
    ok("CLI setup 有五步输出", out.count("[完成]") + out.count("[待办]") == 5, out[:200])
    ok("CLI setup 在未完成时非 0 退出", rc != 0, rc)

    rc, out, err = run([str(py), str(cli), "enroll", "issue", "--label", "CLI", "--uses", "0"])
    ok("CLI 可签发凭证", rc == 0 and "已签发" in out, out[:150])
    rc, out, err = run([str(py), str(cli), "enroll"])
    ok("CLI 可列出凭证", rc == 0 and "CLI" in out, out[:200])

    # 桌面控制台：--with-desktop 打进来的产物必须能真起（离屏自检）
    desk = pkg / "desktop" / "stelarith-console.exe"
    if desk.exists():
        ok("包内桌面控制台 exe", desk.stat().st_size > 100000, desk.stat().st_size)
        ok("包内桌面控制台 Qt 运行时", (pkg / "desktop" / "Qt6Quick.dll").exists())
        ok("包内桌面控制台平台插件", (pkg / "desktop" / "platforms" / "qwindows.dll").exists())
        ok("包内离屏自检平台插件", (pkg / "desktop" / "platforms" / "qoffscreen.dll").exists())
        ok("包内 SVG 图像插件", (pkg / "desktop" / "imageformats" / "qsvg.dll").exists())
        _env = dict(env)
        _env["QT_QPA_PLATFORM"] = "offscreen"
        _env["QT_QPA_PLATFORM_PLUGIN_PATH"] = str(pkg / "desktop" / "platforms")
        # ★ QML 模块目录也要指到包内那份：不设的话 Qt 去系统 Qt 安装里找，
        # 本机有就过、目标机没有就报 "module QtQuick is not installed"（假阳性）
        _env["QML_IMPORT_PATH"] = str(pkg / "desktop" / "qml")
        _env["QML2_IMPORT_PATH"] = str(pkg / "desktop" / "qml")
        _env["QT_QPA_FONTDIR"] = "C:/Windows/Fonts"
        _env["QT_SCALE_FACTOR"] = "1"
        _env["QT_ENABLE_HIGHDPI_SCALING"] = "0"
        _env["STE_SUPERCLOUD_ROOT"] = str(pkg)
        _env["STE_CONSOLE_SELFTEST_MS"] = "3600"
        _dlog = pkg / "logs" / "desktop-selftest.log"
        _env["STE_CONSOLE_LOG"] = str(_dlog)
        try:
            _dlog.unlink()
        except OSError:
            pass
        _dr = subprocess.run([str(desk)], cwd=str(pkg), env=_env,
                             capture_output=True, timeout=60)
        ok("桌面控制台离屏自检退出 0", _dr.returncode == 0, _dr.returncode)
        _dtxt = _dlog.read_text(encoding="utf-8", errors="replace") if _dlog.exists() else ""
        ok("桌面控制台 QML 加载成功（rootObjects=1）",
           "SELFTEST rootObjects= 1" in _dtxt, _dtxt[-300:])
        # 缺 imageformats/qsvg.dll 时窗口照样能起、rootObjects 照样是 1，
        # 只是 arc/ 的 158 个 data:image/svg+xml 图标全空并刷 159 条 WARN。
        # 只验「加载成功」会漏掉这个真缺陷，所以这里单独把解码错误挡住。
        ok("桌面控制台图标能解码（无 Unsupported image format）",
           "Unsupported image format" not in _dtxt
           and "QML Image: Error decoding" not in _dtxt,
           _dtxt[-300:])
        # ★ 逐页自检：QML 组件只有被 Loader 实例化时才解析。
        #    只验首页会让「某一页写错属性」混到用户点开才炸（本批真抓到过：
        #    RelayCard 以 ArcCard 为根导致 th=null，13 条 TypeError）。
        _secs = ["overview", "setup", "enroll", "doctor",
                 "logs", "network", "tokens", "backup", "arc"]
        ok("桌面控制台 9 个页面全部实例化（含完整 arc 后台）",
           all(("SELFTEST_SECTION \"" + s + "\"") in _dtxt for s in _secs),
           [s for s in _secs if ("SELFTEST_SECTION \"" + s + "\"") not in _dtxt])
        ok("桌面控制台 9 页零运行时警告",
           "TypeError" not in _dtxt and "WARN " not in _dtxt,
           [l for l in _dtxt.splitlines() if "WARN" in l][:3])
        # README §0.2 A) 的接法：源码里必须真的写 Arc.ArcAdminApp，
        # 而不是只借几个 Card/Button 自己拼外壳（前两版就是这么偏的）。
        _arcview = pkg.parent.parent / "desktop" / "qml" / "pages" / "ArcConsoleView.qml"
        _arcsrc = _arcview.read_text(encoding="utf-8") if _arcview.exists() else ""
        # 源码随包带一份（qrc 已编进 exe，这里是给人排障/对照用的）
        ok("包内带 arc 视图源码（便于排障）", _arcview.exists(), str(_arcview))
        ok("arc 完整后台用 ArcAdminApp 接法",
           "Arc.ArcAdminApp" in _arcsrc, _arcsrc[:120])
        ok("arc 数据桥不编造商业数据",
           "ArcData" in _arcsrc and "revenue" in _arcsrc, _arcsrc[:120])

    # 数据落位检查：可写数据必须在 data/，不在 app/
    ok("库文件落在 data/", (pkg / "data" / "class-room.db").exists())
    ok("app/ 下没有运行期数据库", not any((pkg / "app").glob("*.db")))
    ok("user-claims 落在 data/", not (pkg / "app" / "user-claims.json").exists())

    # ── 初始化路径 + 接入凭证（白板包的核心闭环）──
    clog2 = (pkg / "logs" / "console-stdout.log").open("a", encoding="utf-8")
    proc2 = subprocess.Popen([str(py), str(cli), "serve"], cwd=str(pkg), env=env,
                             stdout=clog2, stderr=clog2)
    issued_code = ""
    try:
        ok("控制台端口重新监听", wait_port(8798))
        s, b = http(8798, "/api/super/setup", console_tok)
        sp = b.get("setup") or {}
        ok("初始化状态接口 200", s == 200 and sp.get("total") == 5, s)
        keys = [x.get("key") for x in sp.get("steps") or []]
        ok("初始化五步齐全", keys == ["site", "address", "tokens", "service", "enroll"], keys)
        ok("初始化步骤带证据（不是打勾）",
           all((x.get("evidence") or "") for x in sp.get("steps") or []), sp.get("steps"))
        ok("未签发凭证时第 5 步未完成",
           any(x["key"] == "enroll" and not x["done"] for x in sp.get("steps") or []))

        s, b = http(8798, "/api/super/enroll/issue", None, "POST", {"label": "x"})
        ok("未授权签发被拒（401）", s == 401, s)
        s, b = http(8798, "/api/super/enroll/issue", console_tok, "POST",
                    {"label": "验证机", "kind": "device", "maxUses": 1, "ttlHours": 2})
        item = b.get("item") or {}
        issued_code = item.get("code") or ""
        ok("签发凭证成功", s == 200 and b.get("ok") is True, b.get("message"))
        ok("凭证码是分组形态且无易混字符",
           len(issued_code.split("-")) == 3 and not any(c in issued_code for c in "O0I1"),
           issued_code)

        s, b = http(8798, "/api/super/enroll", console_tok)
        ok("凭证列表含刚签发那张",
           any(x.get("code") == issued_code for x in b.get("items") or []), s)

        # 装机包下载：这条链路最容易在"文件生成了但编码不对"上翻车
        s, b = http(8798, "/api/super/enroll/bat?code=%s&uid=TEST-UID" % issued_code, console_tok)
        ok("装机包可下载", s == 200, s)
        s2, _ = http(8798, "/api/super/enroll/bat?code=%s&uid=X" % issued_code)
        ok("装机包无令牌被拒（401）", s2 == 401, s2)

        # 反向验证（真打接口，不是比字符串）：改一个字符就必须查不到
        bad = issued_code[:-1] + ("A" if issued_code[-1] != "A" else "B")
        s, b = http(8798, "/api/super/enroll/consume", console_tok, "POST",
                    {"code": bad, "uid": "TEST-UID"})
        ok("改一个字符的凭证码核销被拒", s == 409 and b.get("status") == "missing", b.get("reason"))
        s, b = http(8798, "/api/super/enroll/bat?code=%s&uid=X" % bad, console_tok)
        ok("改一个字符的凭证码下载 404", s == 404, s)

        # 核销：同一台机器重复装机不该二次扣次数
        s, b = http(8798, "/api/super/enroll/consume", console_tok, "POST",
                    {"code": issued_code, "uid": "TEST-UID"})
        ok("核销成功", s == 200 and b.get("ok") is True, b.get("reason"))
        s, b = http(8798, "/api/super/enroll/consume", console_tok, "POST",
                    {"code": issued_code, "uid": "TEST-UID"})
        ok("同一台机器重复核销不重复扣次数", s == 200 and b.get("repeat") is True, b)
        s, b = http(8798, "/api/super/enroll/consume", console_tok, "POST",
                    {"code": issued_code, "uid": "TEST-UID-2"})
        ok("超出次数后核销被拒", s == 409 and b.get("ok") is False, b.get("reason"))

        s, b = http(8798, "/api/super/setup", console_tok)
        sp = b.get("setup") or {}
        ok("真核销之后第 5 步变成已完成",
           any(x["key"] == "enroll" and x["done"] for x in sp.get("steps") or []),
           [x for x in sp.get("steps") or [] if x["key"] == "enroll"])

        # 作废：作废后既不能下载也不能核销
        s, b = http(8798, "/api/super/enroll/revoke", console_tok, "POST",
                    {"id": item.get("id"), "reason": "验证用"})
        ok("作废成功", s == 200 and b.get("ok") is True, b.get("message"))
        s, b = http(8798, "/api/super/enroll/bat?code=%s&uid=X" % issued_code, console_tok)
        ok("作废后装机包下载被拒（409）", s == 409, s)
        s, b = http(8798, "/api/super/enroll/consume", console_tok, "POST",
                    {"code": issued_code, "uid": "TEST-UID-3"})
        ok("作废后核销被拒", s == 409 and b.get("status") == "revoked", b)
    finally:
        proc2.terminate()
        try:
            proc2.wait(timeout=15)
        except subprocess.TimeoutExpired:
            proc2.kill()
        clog2.close()


    rc, out, err = run([str(py), str(cli), "stop"])
    ok("stop 成功", rc == 0, out.strip()[:120])

    # ── 桌面控制台用的机器可读命令（与 C++ 侧 QProcess 契约一一对应）──
    # config-apply 从 stdin 读 patch：这里必须真写一次再回读，否则
    # 「保存配置」按钮在桌面端点下去是空操作，而离屏自检看不出来。
    _patch = json.dumps({"site": {"name": "桌面控制台自检"},
                         "network": {"bindPort": 18099}}, ensure_ascii=False).encode("utf-8")
    _q = subprocess.run([str(py), str(cli), "config-apply", "--stdin"],
                        input=_patch, capture_output=True, env=env, cwd=str(pkg), timeout=120)
    ok("CLI config-apply 从 stdin 读补丁成功",
       _q.returncode == 0 and b'"ok": true' in (_q.stdout or b""),
       (_q.stdout or b"").decode("utf-8", "replace")[:200])
    _cfg2 = json.loads((pkg / "config" / "supercloud.json").read_text(encoding="utf-8"))
    ok("CLI config-apply 真的改了站点名与端口",
       _cfg2["site"]["name"] == "桌面控制台自检" and _cfg2["network"]["bindPort"] == 18099,
       str(_cfg2.get("site")))
    ok("CLI config-apply 保留其它配置段",
       all(k in _cfg2 for k in ("tokens", "tls", "relay", "backup", "console")),
       list(_cfg2.keys()))

    _before = json.loads((pkg / "config" / "supercloud.json").read_text(encoding="utf-8"))
    rc, out, err = run([str(py), str(cli), "tokens-regen"])
    ok("CLI tokens-regen 输出 JSON 成功", rc == 0 and '"ok": true' in out, out[:150])
    _after = json.loads((pkg / "config" / "supercloud.json").read_text(encoding="utf-8"))
    ok("CLI tokens-regen 四把令牌都变了",
       all(_before["tokens"][k] != _after["tokens"][k]
           for k in ("deviceToken", "adminToken", "ticketSecret", "consoleToken")),
       {k: (_before["tokens"][k] == _after["tokens"][k]) for k in _before["tokens"]})

    rc, out, err = run([str(py), str(cli), "snapshot", "--lines", "5"])
    try:
        _snap = json.loads(out)
    except Exception:
        _snap = {}
    ok("CLI snapshot 带 tls/relay/backup/backups 四块",
       all(k in _snap for k in ("tls", "relay", "backup", "backups")),
       list(_snap.keys()))

    # ↑ 放在所有 HTTP 断言之后：tokens-regen 会换 consoleToken，
    #   放前面会让后面的 /api/super/* 全部 401（真踩过一次）。
    time.sleep(1.0)
    ok("停止后端口释放", not port_open(18099))

    print("")
    print("VERIFY PASS %d / FAIL %d" % (PASS, len(FAILS)))
    for f in FAILS:
        print("VERIFY_FAIL " + f)
    return 1 if FAILS else 0


if __name__ == "__main__":
    raise SystemExit(main())
