"""控制台 HTTP 服务：只是一个薄壳，所有判断都在别的模块里。

为什么不用 FastAPI / Flask：这个包要能在"什么都没装"的 Windows 上跑，
所以只用标准库 http.server。功能不多，够用。

安全边界（重要）：
· 默认只绑 127.0.0.1 —— 远程访问要用户自己改，且改的时候会看到警告。
· 所有写操作要求 X-Console-Token 头，值等于配置里的 consoleToken。
· 用常量时间比较，防时序侧信道。
· 不实现任何"任意命令执行"接口。要跑什么命令，都必须是本文件里写死的动作。
"""

import hmac
import json
import mimetypes
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import urlparse, parse_qs

from . import paths
from . import config as cfgmod
from . import health as healthmod
from . import backup as backupmod
from . import doctor as doctormod
from . import proc as procmod
from . import secrets as sec
from . import setup as setupmod
from . import pairing as pairingmod
from . import instance_urls as iumod


def _same(a: str, b: str) -> bool:
    """常量时间比较。两边都转 bytes，长度不等直接 False（不泄露长度差）。"""
    ab = str(a or "").encode("utf-8")
    bb = str(b or "").encode("utf-8")
    if len(ab) != len(bb):
        return False
    return hmac.compare_digest(ab, bb)


class Handler(BaseHTTPRequestHandler):
    server_version = "StelarithSuperCloud/1.0"
    protocol_version = "HTTP/1.1"

    # ── 工具 ──
    def _json(self, code: int, payload: dict) -> None:
        body = json.dumps(payload, ensure_ascii=False).encode("utf-8")
        self.send_response(code)
        self.send_header("content-type", "application/json; charset=utf-8")
        self.send_header("content-length", str(len(body)))
        self.send_header("cache-control", "no-store")
        self.end_headers()
        self.wfile.write(body)

    def _file(self, path: Path, ctype: str = None) -> None:
        if not path.exists() or not path.is_file():
            self._json(404, {"ok": False, "error": "文件不存在"})
            return
        data = path.read_bytes()
        self.send_response(200)
        self.send_header("content-type", ctype or mimetypes.guess_type(path.name)[0] or "application/octet-stream")
        self.send_header("content-length", str(len(data)))
        self.send_header("cache-control", "no-store")
        self.end_headers()
        self.wfile.write(data)

    def _auth_ok(self) -> bool:
        """写操作鉴权。读操作（状态 / 体检 / 日志）也要求令牌 ——
        这些内容含路径与令牌指纹，不该裸奔在局域网里。"""
        cfg = cfgmod.load()
        expect = str(cfg.get("tokens", {}).get("consoleToken") or "")
        got = self.headers.get("x-console-token", "")
        if not expect:
            return False
        return _same(got, expect)

    def _auth_ok_q(self) -> bool:
        """下载链接用的鉴权：浏览器点 <a download> 发不出自定义头，所以容忍 ?t= 令牌。

        为什么可以接受：控制台默认只听 127.0.0.1，且这两个下载本身已经在
        令牌保护的页面后面；把令牌放进 URL 的代价是它会进浏览器历史，
        所以只给这两个导出端点用，其余端点一律只认请求头。
        """
        if self._auth_ok():
            return True
        q = parse_qs(urlparse(self.path).query)
        got = (q.get("t") or [""])[0]
        expect = str(cfgmod.load().get("tokens", {}).get("consoleToken") or "")
        return bool(expect) and _same(got, expect)

    def _body(self) -> dict:
        try:
            n = int(self.headers.get("content-length") or 0)
        except ValueError:
            return {}
        if n <= 0 or n > 1024 * 1024:
            return {}
        raw = self.rfile.read(n)
        try:
            v = json.loads(raw.decode("utf-8"))
            return v if isinstance(v, dict) else {}
        except Exception:
            return {}

    def log_message(self, fmt, *args):
        # 打进文件，不打到控制台（控制台窗口会被关掉，日志就丢了）
        try:
            with open(paths.CONSOLE_LOG, "a", encoding="utf-8") as f:
                f.write("%s %s\n" % (time.strftime("%Y-%m-%d %H:%M:%S"), fmt % args))
        except OSError:
            pass

    # ── 路由 ──
    def do_GET(self):
        u = urlparse(self.path)
        p = u.path

        if p in ("/", "/index.html", "/console"):
            self._file(paths.CONSOLE_DIR / "console.html", "text/html; charset=utf-8")
            return
        if p.startswith("/assets/"):
            rel = p[len("/assets/"):]
            target = (paths.CONSOLE_DIR / "assets" / rel).resolve()
            # 目录穿越防护：解析后必须仍在 assets 内
            try:
                target.relative_to((paths.CONSOLE_DIR / "assets").resolve())
            except ValueError:
                self._json(403, {"ok": False, "error": "非法路径"})
                return
            self._file(target)
            return

        if p == "/api/super/status":
            if not self._auth_ok():
                self._json(401, {"ok": False, "error": "需要控制台令牌"})
                return
            cfg = cfgmod.load()
            self._json(200, {
                "ok": True,
                "version": __import__("supercloud").__version__,
                "root": str(paths.ROOT),
                "cloud": procmod.cloud_status(),
                "configExists": cfg.get("_exists"),
                "warnings": cfg.get("_warnings") or [],
                "network": cfg.get("network"),
                "console": cfg.get("console"),
            })
            return

        if p == "/api/super/config":
            if not self._auth_ok():
                self._json(401, {"ok": False, "error": "需要控制台令牌"})
                return
            cfg = cfgmod.load()
            safe = {k: v for k, v in cfg.items() if not k.startswith("_")}
            # 令牌回给界面时打码，只在"重新生成"时才给明文
            safe["tokens"] = {k: _mask(v) for k, v in (safe.get("tokens") or {}).items()}
            self._json(200, {"ok": True, "config": safe, "warnings": cfg.get("_warnings") or []})
            return

        if p == "/api/super/doctor":
            if not self._auth_ok():
                self._json(401, {"ok": False, "error": "需要控制台令牌"})
                return
            self._json(200, doctormod.run(cfgmod.load()))
            return

        if p == "/api/super/probe":
            if not self._auth_ok():
                self._json(401, {"ok": False, "error": "需要控制台令牌"})
                return
            cfg = cfgmod.load()
            r = healthmod.probe_cloud(cfg)
            r["relay"] = healthmod.probe_relay(cfg)
            self._json(200, r)
            return

        if p == "/api/super/log":
            if not self._auth_ok():
                self._json(401, {"ok": False, "error": "需要控制台令牌"})
                return
            which = (parse_qs(u.query).get("file") or ["cloud"])[0]
            try:
                lines = int((parse_qs(u.query).get("lines") or ["200"])[0])
            except ValueError:
                lines = 200
            lines = max(20, min(lines, 2000))
            path = {
                "cloud": paths.CLOUD_LOG,
                "error": paths.CLOUD_ERR_LOG,
                "console": paths.CONSOLE_LOG,
                "backup": paths.LOGS_DIR / "backup.log",
            }.get(which, paths.CLOUD_LOG)
            text = _tail(path, lines)
            self._json(200, {"ok": True, "file": which, "path": str(path), "text": text})
            return

        if p == "/api/super/backups":
            if not self._auth_ok():
                self._json(401, {"ok": False, "error": "需要控制台令牌"})
                return
            cfg = cfgmod.load()
            self._json(200, {
                "ok": True,
                "items": backupmod.list_backups(),
                "inventory": backupmod.inventory(),
                "settings": cfg.get("backup"),
            })
            return

        if p == "/api/super/setup":
            if not self._auth_ok():
                self._json(401, {"ok": False, "error": "需要控制台令牌"})
                return
            self._json(200, {"ok": True, "setup": setupmod.status()})
            return

        if p == "/api/super/enroll":
            if not self._auth_ok():
                self._json(401, {"ok": False, "error": "需要控制台令牌"})
                return
            cfg = cfgmod.load()
            self._json(200, {
                "ok": True,
                "items": pairingmod.listing(),
                "summary": pairingmod.summary(),
                # 装机信封需要云端地址与设备令牌；地址没配就直说缺什么，不生成半张信封
                "ready": bool(iumod.normalize_base(str((cfg.get("network") or {}).get("publicBase") or ""))),
                "publicBase": str((cfg.get("network") or {}).get("publicBase") or ""),
            })
            return

        if p in ("/api/super/enroll/env", "/api/super/enroll/bat"):
            # 下载端点：浏览器 <a download> 发不出自定义头，走 ?t= 令牌
            if not self._auth_ok_q():
                self._json(401, {"ok": False, "error": "需要控制台令牌（?t= 或 x-console-token）"})
                return
            q = parse_qs(u.query)
            code = (q.get("code") or [""])[0]
            uid = (q.get("uid") or [""])[0]
            cfg = cfgmod.load()
            item, st = pairingmod.find(code)
            if item is None:
                self._json(404, {"ok": False, "error": "凭证不存在"})
                return
            if st != "active":
                self._json(409, {"ok": False, "error": "凭证状态是 %s，不能用于装机" % st})
                return
            base = iumod.normalize_base(str((cfg.get("network") or {}).get("publicBase") or ""))
            if not base:
                self._json(409, {"ok": False, "error": "对外地址未配置：先填 network.publicBase，否则信封里的地址是空的"})
                return
            payload = pairingmod.join_payload(cfg, item["code"])
            if p.endswith("/env"):
                body = pairingmod.env_text(payload, uid).encode("utf-8")
                name = "agent.env"
                ctype = "text/plain; charset=utf-8"
            else:
                body = pairingmod.install_bat(payload, uid).encode("ascii", "replace")
                name = "install-agent-%s.bat" % (uid or "device")
                ctype = "application/octet-stream"
            self.send_response(200)
            self.send_header("content-type", ctype)
            self.send_header("content-length", str(len(body)))
            self.send_header("content-disposition", 'attachment; filename="%s"' % name)
            self.send_header("cache-control", "no-store")
            self.end_headers()
            self.wfile.write(body)
            return

        self._json(404, {"ok": False, "error": "未知路径 %s" % p})

    def do_POST(self):
        u = urlparse(self.path)
        p = u.path
        if not self._auth_ok():
            self._json(401, {"ok": False, "error": "需要控制台令牌"})
            return

        if p == "/api/super/config":
            body = self._body()
            incoming = body.get("config") or {}
            cur = cfgmod.load()
            # 令牌字段如果回的是打码值，说明用户没改，保留原值
            toks = incoming.get("tokens") or {}
            for k, v in list(toks.items()):
                if str(v).startswith("•"):
                    toks[k] = (cur.get("tokens") or {}).get(k, "")
            incoming["tokens"] = toks
            merged = _merge_sections(cur, incoming)
            problems = cfgmod.validate(merged)
            cfgmod.save(merged)
            cfgmod.write_env_file(merged)
            self._json(200, {"ok": True, "problems": problems,
                             "restarted": False,
                             "message": "已保存；改端口/地址后需点「重启云端」才生效"})
            return

        if p == "/api/super/tokens":
            cur = cfgmod.load()
            cur.setdefault("tokens", {}).update(sec.generate_set())
            cfgmod.save(cur)
            cfgmod.write_env_file(cur)
            self._json(200, {"ok": True, "tokens": cur["tokens"],
                             "message": "四把令牌已重新生成；设备令牌变了，所有教室机需重新下发"})
            return

        if p == "/api/super/setup/apply":
            body = self._body()
            r = setupmod.apply_bootstrap(
                site_name=str(body.get("siteName") or ""),
                school_name=str(body.get("schoolName") or ""),
                public_base=str(body.get("publicBase") or ""),
                bind_host=str(body.get("bindHost") or ""),
                bind_port=int(body.get("bindPort") or 0),
                console_port=int(body.get("consolePort") or 0),
            )
            r["message"] = "已保存" + ("：" + "、".join(r.get("changed") or []) if r.get("changed") else "（没有改动）")
            self._json(200, r)
            return

        if p == "/api/super/enroll/issue":
            body = self._body()
            try:
                max_uses = int(body.get("maxUses") or 0)
            except (TypeError, ValueError):
                max_uses = 0
            try:
                ttl_hours = int(body.get("ttlHours") or 0)
            except (TypeError, ValueError):
                ttl_hours = 0
            item = pairingmod.issue(
                label=str(body.get("label") or ""),
                kind=str(body.get("kind") or pairingmod.KIND_DEVICE),
                max_uses=max_uses,
                ttl_hours=ttl_hours,
                note=str(body.get("note") or ""),
            )
            self._json(200, {"ok": True, "item": item,
                             "message": "已签发 %s（%s）" % (item["code"], item["label"])})
            return

        if p == "/api/super/enroll/revoke":
            body = self._body()
            self._json(200, pairingmod.revoke(str(body.get("id") or ""), str(body.get("reason") or "")))
            return

        if p == "/api/super/enroll/consume":
            # 供安装端点调用（这里也暴露成 HTTP，便于批量装机的脚本化）
            body = self._body()
            r = pairingmod.consume(str(body.get("code") or ""), str(body.get("uid") or ""),
                                   str(body.get("note") or ""))
            self._json(200 if r.get("ok") else 409, r)
            return

        if p == "/api/super/action":
            body = self._body()
            action = str(body.get("action") or "")
            cfg = cfgmod.load()
            if action == "start":
                self._json(200, procmod.start_cloud(cfg))
            elif action == "stop":
                self._json(200, procmod.stop_cloud(cfg))
            elif action == "restart":
                self._json(200, procmod.restart_cloud(cfg))
            elif action == "backup":
                self._json(200, backupmod.run(cfg))
            elif action == "apply":
                # 保存 + 重启一步到位
                cfgmod.write_env_file(cfg)
                r = procmod.restart_cloud(cfg)
                r["message"] = "配置已应用并重启；" + str(r.get("message", ""))
                self._json(200, r)
            else:
                self._json(400, {"ok": False, "error": "不认识的动作：%s" % action})
            return

        self._json(404, {"ok": False, "error": "未知路径 %s" % p})


def _mask(v: str) -> str:
    """令牌打码：只留头 3 尾 3，中间用 • 填。空值返回空串（好判"还没生成"）。"""
    s = str(v or "")
    if not s:
        return ""
    if len(s) <= 8:
        return "•" * len(s)
    return s[:3] + "•" * 8 + s[-3:]


def _merge_sections(cur: dict, incoming: dict) -> dict:
    """把界面提交的分组合并进现有配置，保留未知键。"""
    out = {k: v for k, v in cur.items() if not k.startswith("_")}
    for section, val in (incoming or {}).items():
        if section.startswith("_"):
            continue
        if isinstance(val, dict) and isinstance(out.get(section), dict):
            out[section] = {**out[section], **val}
        else:
            out[section] = val
    return out


def _tail(path: Path, n: int) -> str:
    """读日志最后 n 行。文件大时只读尾部 256KB，避免把整个 log 读进内存。"""
    if not path.exists():
        return "（还没有日志）"
    try:
        size = path.stat().st_size
        with open(path, "rb") as f:
            if size > 262144:
                f.seek(size - 262144)
            raw = f.read()
        text = raw.decode("utf-8", "replace")
        lines = text.splitlines()
        return "\n".join(lines[-n:])
    except OSError as e:
        return "读取失败：%s" % e


class ConsoleServer:
    """控制台服务：可起可停，给 CLI 的 serve 命令用。"""

    def __init__(self, cfg: dict):
        self.cfg = cfg
        con = cfg.get("console", {})
        self.host = str(con.get("bindHost") or "127.0.0.1")
        self.port = int(con.get("port") or 8798)
        self.httpd = None

    def start(self) -> str:
        self.httpd = ThreadingHTTPServer((self.host, self.port), Handler)
        self.httpd.daemon_threads = True
        t = threading.Thread(target=self.httpd.serve_forever, name="superconsole", daemon=True)
        t.start()
        host = "127.0.0.1" if self.host in ("0.0.0.0", "::", "") else self.host
        return "http://%s:%d/" % (host, self.port)

    def stop(self) -> None:
        if self.httpd:
            self.httpd.shutdown()
            self.httpd.server_close()
            self.httpd = None

