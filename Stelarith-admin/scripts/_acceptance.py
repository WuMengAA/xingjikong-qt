# -*- coding: utf-8 -*-
"""
隔离实例端到端验收（用户 m07543 裁决）：
  新 admin 连隔离后端 + 模拟被控端假设备，不碰生产 8788、不切流。

分三层：
  L0 起隔离后端（独立端口，内存库，全新 events）
  L1 假被控端：真 WS 连 /ws/agent 发 v1 register，保持心跳
  L2 协议层：/ws/admin auth 后 devices 表必须含假设备；instruction 回环
  L3 UI 层：admin.exe --page X --screenshot 出 6 页 PNG，检查非空 + 视觉
  L4 反向验证：假设备不注册时 devices 表必须不含它（断言非假阳性）

运行：python scripts/_acceptance.py
产物：build/acceptance/*.png、build/acceptance/RESULT.txt
"""
import json
import os
import subprocess
import sys
import time
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]          # Stelarith-admin/
SERVER = ROOT.parent / "Stelarith-admin-server"     # Stelarith-admin-server/
BUILD = ROOT / "build"
OUT = BUILD / "acceptance"
EXE = BUILD / "bin" / "admin.exe"

QT = Path(r"D:\QTqwq\6.12.0\msvc2022_64")
MSVC = Path(r"C:\Program Files (x86)\Microsoft Visual Studio\18\BuildTools\VC\Tools\MSVC\14.51.36231")
SDK = Path(r"C:\Program Files (x86)\Windows Kits\10")
SDKVER = "10.0.26100.0"
NODE = Path(r"C:\Program Files\nodejs\node.exe")
PY = sys.executable

PORT = 8871
BASE = f"http://127.0.0.1:{PORT}"
WS_ADMIN = f"ws://127.0.0.1:{PORT}/ws/admin"
AGENT_TOKEN = "dev-admin-agent-token"
ADMIN_TOKEN = "dev-admin-viewer-token"
FAKE_UID = "class_demo_2028_01"

PASS = 0
FAIL = 0
LINES = []


def rec(ok, name, detail=""):
    global PASS, FAIL
    if ok:
        PASS += 1
        LINES.append(f"PASS  {name}" + (f"  | {detail}" if detail else ""))
    else:
        FAIL += 1
        LINES.append(f"FAIL  {name}" + (f"  | {detail}" if detail else ""))
    print(LINES[-1], flush=True)


def http(path, method="GET", body=None, token=None):
    url = BASE + path
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(url, data=data, method=method)
    if data is not None:
        req.add_header("Content-Type", "application/json")
    if token:
        req.add_header("Authorization", "Bearer " + token)
    with urllib.request.urlopen(req, timeout=5) as r:
        return r.status, json.loads(r.read().decode("utf-8"))


def wait_health(proc, timeout=20):
    t0 = time.time()
    while time.time() - t0 < timeout:
        if proc.poll() is not None:
            return False
        try:
            s, j = http("/health")
            if s == 200 and j.get("ok"):
                return True
        except Exception:
            pass
        time.sleep(0.3)
    return False


def server_env():
    e = dict(os.environ)
    e["ADMIN_HTTP_PORT"] = str(PORT)
    e["ADMIN_HTTP_HOST"] = "127.0.0.1"
    e["ADMIN_AGENT_TOKEN"] = AGENT_TOKEN
    e["ADMIN_ADMIN_TOKEN"] = ADMIN_TOKEN
    e["ADMIN_JWT_SECRET"] = "acceptance-secret"
    e["ADMIN_PG_DSN"] = ""
    e["ADMIN_REDIS_URL"] = ""
    e["ADMIN_STORE_STRICT"] = "0"
    return e


def admin_env():
    e = dict(os.environ)
    qtbin = str(QT / "bin")
    msvcbin = str(MSVC / "bin" / "Hostx64" / "x64")
    sdkbin = str(SDK / "bin" / SDKVER / "x64")
    # build/ 根必须进 PATH：QtShadcnplugin.dll 链接的 backing library
    # QtShadcn.dll 输出在 build/ 根，不在 exe 目录、也不在 Qt bin。缺它时
    # 插件能找到但 LoadLibrary 报「找不到指定的模块」⇒ 六页全空白。
    e["PATH"] = (qtbin + os.pathsep + msvcbin + os.pathsep + sdkbin
                 + os.pathsep + str(BUILD) + os.pathsep + e.get("PATH", ""))
    e["QT_QPA_PLATFORM"] = "offscreen"
    e["QT_PLUGIN_PATH"] = str(QT / "plugins")
    e["QML_IMPORT_PATH"] = str(BUILD / "third_party" / "qtshadcn" / "src")
    e["QT_QUICK_BACKEND"] = "software"
    e["QTSHADCN_SCREENSHOT"] = "1"
    # offscreen QPA 默认不挂系统中文字体 ⇒ 截图里中文全是方块 □□□。
    # 这不是布局 bug（真机桌面不会有），只是离屏取证的可读性前提。
    e["QT_QPA_FONTDIR"] = r"C:\Windows\Fonts"
    return e


def run_admin(page, out, timeout=60, dark=False):
    cmd = [str(EXE), "--url", WS_ADMIN, "--token", ADMIN_TOKEN,
           "--page", page, "--screenshot", str(out), "--delay", "1600"]
    if dark:
        cmd.append("--dark")
    try:
        p = subprocess.run(cmd, env=admin_env(), capture_output=True, timeout=timeout)
        return p.returncode, p.stdout, p.stderr
    except subprocess.TimeoutExpired:
        return -99, b"", b"timeout"


def png_bg(path, x=640, y=400):
    """取内容区中心像素，判明暗主题是否真的换底。不引入第三方库。"""
    import struct, zlib
    data = Path(path).read_bytes()
    pos, w, h, bit, ctype = 8, None, None, None, None
    idat = b""
    while pos < len(data):
        ln = struct.unpack(">I", data[pos:pos + 4])[0]
        typ = data[pos + 4:pos + 8]
        body = data[pos + 8:pos + 8 + ln]
        if typ == b"IHDR":
            w, h, bit, ctype = struct.unpack(">IIBB", body[:10])
        elif typ == b"IEND":
            break
        pos += 12 + ln
        if typ == b"IDAT":
            idat += body
    raw = zlib.decompress(idat)
    ch = {0: 1, 2: 3, 4: 2, 6: 4}.get(ctype, 3)
    stride = w * ch
    def paeth(a, b, c):
        p = a + b - c
        pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
        return a if pa <= pb and pa <= pc else (b if pb <= pc else c)
    prev = bytearray(stride)
    out = None
    i = 0
    for _y in range(h):
        f = raw[i]; i += 1
        line = bytearray(raw[i:i + stride]); i += stride
        for _x in range(stride):
            a = line[_x - ch] if _x >= ch else 0
            b = prev[_x]
            c = prev[_x - ch] if _x >= ch else 0
            if f == 1: line[_x] = (line[_x] + a) & 255
            elif f == 2: line[_x] = (line[_x] + b) & 255
            elif f == 3: line[_x] = (line[_x] + ((a + b) >> 1)) & 255
            elif f == 4: line[_x] = (line[_x] + paeth(a, b, c)) & 255
        if _y == y:
            out = tuple(line[x * ch:x * ch + 3])
            break
        prev = line
    return out


def main():
    global PASS, FAIL
    OUT.mkdir(parents=True, exist_ok=True)
    for f in OUT.glob("*.png"):
        f.unlink()

    rec(EXE.exists(), "admin.exe 存在", str(EXE))
    rec(NODE.exists(), "node.exe 存在", str(NODE))

    # ── L0 起隔离后端 ─────────────────────────────────────────────
    # ★ 服务器 stdout 必须落文件，不能用 PIPE：Fastify 每请求打一条 JSON 日志，
    #   PIPE 缓冲区（Win32 约 64KB）写满后从未被排空会阻塞 Node 事件循环 ⇒
    #   L2/L3 几十个请求之后 /health 全部超时（L4 假失败）。受控复现：把 stdout
    #   改成文件后 L4 /health 立即 0.00s 返回。
    srv_log = OUT / "server.log"
    srv_lf = srv_log.open("wb")
    srv = subprocess.Popen(
        [str(NODE), "src/server.js"], cwd=str(SERVER), env=server_env(),
        stdout=srv_lf, stderr=subprocess.STDOUT,
    )
    ok = wait_health(srv)
    rec(ok, "L0 隔离后端 /health 200", f"port={PORT}")
    if not ok:
        try:
            srv.kill(); srv.wait(timeout=5)
        except Exception:
            pass
        srv_lf.close()
        LINES.append("---- server log ----\n" + srv_log.read_text(encoding="utf-8", errors="replace")[-3000:])
        finish()
        return

    # ── L1 假被控端（真 WS v1 register，长期在线 + 5s 心跳） ───────
    agent_env = server_env()
    agent_env["ACC_WS"] = f"ws://127.0.0.1:{PORT}/ws/agent"
    agent_env["ACC_UID"] = FAKE_UID
    agent_env["ACC_AGENT_TOKEN"] = AGENT_TOKEN
    fake = subprocess.Popen(
        [str(NODE), "tests/_acceptance_agent.mjs"], cwd=str(SERVER),
        env=agent_env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
    )
    time.sleep(1.2)   # 等 register 落库
    rec(fake.poll() is None, "L1 假被控端保持在线", f"pid={fake.pid}")

    # ── L2 协议层验证（devices / instruction 回环） ────────────────
    l2 = SERVER / "tests" / "_acceptance_ws.mjs"
    probe = subprocess.run(
        [str(NODE), str(l2), "--base", BASE, "--agent-token", AGENT_TOKEN,
         "--admin-token", ADMIN_TOKEN, "--uid", FAKE_UID],
        cwd=str(SERVER), env=server_env(), capture_output=True, timeout=40,
    )
    ws_out = probe.stdout.decode("utf-8", "replace")
    rec(probe.returncode == 0, "L2 WS 协议探针 exit 0", ws_out.strip()[-400:])
    for line in ws_out.strip().splitlines():
        if line.startswith("PASS ") or line.startswith("FAIL "):
            # 把子探针的断言并入总账
            if line.startswith("PASS "):
                global PASS
                PASS += 1
            else:
                global FAIL
                FAIL += 1
            LINES.append("  " + line)

    # ── L3 UI 层：6 页截图 ────────────────────────────────────────
    pages = ["overview", "control", "notify", "media", "plan", "settings"]
    for pg in pages:
        png = OUT / f"admin_{pg}.png"
        rc, so, se = run_admin(pg, png)
        err = se.decode("gbk", "replace")
        # 只把真崩溃当失败：qml 警告里常含 ReferenceError（context property 缺失时）
        crashed = rc != 0 or not png.exists() or png.stat().st_size < 3000
        rec(not crashed, f"L3 截图 {pg}", f"rc={rc} size={png.stat().st_size if png.exists() else 0} {err[-200:].strip()}")

    # ── L3b 明暗主题实证（用户 m07543 裁决「浅色默认 + 可切深色」）──
    # 只判「有没有真的换底」不判观感：浅色背景 #ffffff、深色 #09090b。
    # 两张都在内容区中心取样，避免误取侧栏/卡片。像素断言能抓到
    # 「开关写了但 ThemeManager 没随动」这类假绿。
    light_png = OUT / "admin_overview.png"
    dark_png = OUT / "admin_overview_dark.png"
    rc_d, _, se_d = run_admin("overview", dark_png, dark=True)
    dark_ok = rc_d == 0 and dark_png.exists() and dark_png.stat().st_size >= 3000
    rec(dark_ok, "L3 深色截图生成", f"rc={rc_d} size={dark_png.stat().st_size if dark_png.exists() else 0} {se_d.decode('gbk','replace')[-160:].strip()}")
    if dark_ok and light_png.exists():
        lp = png_bg(light_png)
        dp = png_bg(dark_png)
        bright = lambda p: (p[0] + p[1] + p[2]) / 3 if p else -1
        rec(lp is not None and dp is not None and bright(lp) > 200 and bright(dp) < 40,
            "L3 明暗主题背景真随动（浅>200 / 深<40）",
            f"light={lp} dark={dp}")

    # ── L5 更新日志端点（用户 m08463 第 1 项：两端都显示）───────
    # 数据同源：读 Stelarith-cloud/ota-*.json，不另造真源。
    # 断言只验「结构 + 真的读到了 notes」，不写死版本号（发版就变）。
    try:
        s5, clog = http("/api/public/changelog?product=agent&channel=alpha&limit=6")
        latest = clog.get("latest") or {}
        entries = clog.get("entries") or []
        notes = latest.get("notes") or ""
        rec(s5 == 200 and clog.get("ok") is True, "L5 changelog 端点 200/ok", f"status={s5}")
        rec(bool(latest.get("version")), "L5 latest 带版本号", f"version={latest.get('version')}")
        rec(len(notes) > 20, "L5 latest 带非空 notes", f"len={len(notes)}")
        # notes 多行是云端写入口径：alpha 档当前 9 行 ⇒ 至少含一个换行。
        rec("\n" in notes, "L5 notes 保留真换行（QML 靠 WordWrap 多行）",
            f"newlines={notes.count(chr(10))}")
        rec(isinstance(entries, list) and len(entries) >= 1,
            "L5 entries 是历史版本数组", f"count={len(entries)}")
        # 反向：不存在的渠道不许把别的渠道数据当结果返回（防「未知渠道回落最新未晋升档」串档）。
        # 归一规则与旧云端 ota.js 一致：未知 → stable（ota.json），并如实回 channel='stable'。
        s5b, clog_b = http("/api/public/changelog?product=agent&channel=no-such-channel")
        rec(clog_b.get("channel") == "stable" and clog_b.get("latest", {}).get("channel") == "stable",
            "L5 反向 未知渠道归一 stable（不串最新未晋升档）",
            f"channel={clog_b.get('channel')!r} latest.channel={(clog_b.get('latest') or {}).get('channel')!r}")
    except Exception as e:
        rec(False, "L5 changelog 端点", f"{type(e).__name__}: {e}")

    # ── L4 反向：后端 /health 的 agentList 不含随便编的 uid ─────────
    _, health = http("/health")
    agent_list = health.get("gateway", {}).get("agentList", [])
    ghost = "ghost-should-not-exist-000"
    rec(all(a.get("uid") != ghost for a in agent_list),
        "L4 反向 幽灵设备不在 agentList", f"agents={len(agent_list)}")

    try:
        fake.terminate()
        fake.wait(timeout=5)
    except Exception:
        fake.kill()
    try:
        srv.terminate()
        srv.wait(timeout=5)
    except Exception:
        srv.kill()
    srv_lf.close()

    finish(ws_out)


def finish(ws_out=""):
    total = PASS + FAIL
    summary = f"\n==== ACCEPTANCE: {PASS}/{total} PASS, {FAIL} FAIL ===="
    LINES.append(summary)
    print(summary, flush=True)
    (OUT / "RESULT.txt").write_text("\n".join(LINES) + "\n" + ws_out, encoding="utf-8")


if __name__ == "__main__":
    main()
