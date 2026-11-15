"""健康探测：不是"进程还在"，而是"服务真的能回应"。

为什么两者要分开：本仓库实测过一个真事故 —— PM2 里进程 status=online、
日志正常、端口不响应（isDirect 判据在 fork 容器下恒 false）。
只看进程会得出"一切正常"的错误结论。
"""

import json
import socket
import time
import urllib.error
import urllib.request


def port_open(host: str, port: int, timeout: float = 0.8) -> bool:
    """TCP 层能不能连上。比 HTTP 更基础，能区分"没监听"与"监听了但报错"。"""
    for probe in _hosts(host):
        s = socket.socket()
        s.settimeout(timeout)
        try:
            if s.connect_ex((probe, port)) == 0:
                return True
        except OSError:
            pass
        finally:
            s.close()
    return False


def _hosts(bind_host: str) -> list:
    """把 0.0.0.0 / :: 这种"监听所有"换成能连的地址。"""
    h = (bind_host or "").strip()
    if h in ("", "0.0.0.0", "::", "*"):
        return ["127.0.0.1"]
    if h == "::1":
        return ["::1", "127.0.0.1"]
    return [h]


def http_get(host: str, port: int, path: str, timeout: float = 4.0, headers: dict = None) -> dict:
    """打一个 GET，返回 {status, body, error}。不抛异常，让调用方统一处理。"""
    last = ""
    for probe in _hosts(host):
        url = "http://%s:%d%s" % (probe, port, path)
        if ":" in probe and not probe.startswith("["):
            url = "http://[%s]:%d%s" % (probe, port, path)
        req = urllib.request.Request(url, headers=headers or {})
        try:
            with urllib.request.urlopen(req, timeout=timeout) as r:
                raw = r.read()
                try:
                    body = json.loads(raw.decode("utf-8", "replace"))
                except Exception:
                    body = {"_raw": raw[:400].decode("utf-8", "replace")}
                return {"status": r.status, "body": body, "error": ""}
        except urllib.error.HTTPError as e:
            raw = e.read()
            try:
                body = json.loads(raw.decode("utf-8", "replace"))
            except Exception:
                body = {"_raw": raw[:400].decode("utf-8", "replace")}
            # 401/403 也是"服务活着"的证据，不算错误
            return {"status": e.code, "body": body, "error": ""}
        except Exception as e:
            last = str(e)
    return {"status": 0, "body": {}, "error": last or "连不上"}


def probe_cloud(cfg: dict, timeout: float = 4.0) -> dict:
    """一次完整探测：端口通不通 + HTTP 有没有回应 + 令牌有没有配错。

    返回的 checks 每一项都带 ok / detail，控制台直接按行渲染。
    """
    net = cfg.get("network", {})
    host = str(net.get("bindHost") or "0.0.0.0")
    port = int(net.get("bindPort") or 8788)
    tok = str(cfg.get("tokens", {}).get("adminToken") or "")
    checks = []

    t0 = time.time()
    opened = port_open(host, port, timeout=1.2)
    checks.append({
        "name": "端口监听",
        "ok": opened,
        "detail": ("%s:%d 可连接" % (_hosts(host)[0], port)) if opened else ("%s:%d 连不上" % (_hosts(host)[0], port)),
    })
    if not opened:
        return {"ok": False, "checks": checks, "elapsedMs": int((time.time() - t0) * 1000)}

    pub = http_get(host, port, "/api/public/ota", timeout=timeout)
    checks.append({
        "name": "公开端点",
        "ok": pub["status"] == 200,
        "detail": ("/api/public/ota → %d" % pub["status"]) if pub["status"] else ("失败：%s" % pub["error"]),
    })

    guard = http_get(host, port, "/api/devices", timeout=timeout)
    checks.append({
        "name": "鉴权门",
        "ok": guard["status"] in (401, 403),
        "detail": ("无令牌被拒（%d）—— 正确" % guard["status"]) if guard["status"] in (401, 403)
                  else ("无令牌竟然返回 %d —— 鉴权可能失效" % guard["status"]),
    })

    if tok:
        authed = http_get(host, port, "/api/devices", timeout=timeout,
                          headers={"authorization": "Bearer " + tok})
        checks.append({
            "name": "管理令牌",
            "ok": authed["status"] == 200,
            "detail": ("带令牌 → 200" if authed["status"] == 200
                       else "带令牌仍被拒（%d）—— 令牌不匹配" % authed["status"]),
        })

    ok = all(c["ok"] for c in checks)
    return {"ok": ok, "checks": checks, "elapsedMs": int((time.time() - t0) * 1000)}


def probe_relay(cfg: dict) -> list:
    """中继端口的探测。关闭的端口不该算失败。"""
    relay = cfg.get("relay", {})
    out = []
    for kind, key, enabled_key in (("UDP", "udpPort", "udpEnabled"), ("TCP", "tcpPort", "tcpEnabled")):
        if not relay.get(enabled_key, True):
            out.append({"name": kind + " 中继", "ok": True, "detail": "已关闭（配置项）"})
            continue
        port = int(relay.get(key) or 0)
        # UDP 不能用 TCP connect 探；只能看端口有没有被占（这里退而求其次报配置）
        if kind == "TCP":
            up = port_open("127.0.0.1", port, timeout=0.8)
            out.append({"name": "TCP 中继", "ok": up,
                        "detail": ("%d 可连接" % port) if up else "%d 连不上" % port})
        else:
            out.append({"name": "UDP 中继", "ok": True,
                        "detail": "%d（UDP 无连接，无法用 TCP 探活；以云端日志为准）" % port})
    return out

