"""一份快照：把界面上要看的全部状态，一次性算成 JSON。

为什么要有它（而不是让界面分别调五个端点）：
  桌面控制台是一棵 Qt 应用，它没有浏览器的 fetch。让它为每一块面板各跑一次
  python 子进程，会得到五个**不同时刻**的读数 —— 于是"服务在跑但体检说没跑"
  这种自相矛盾一定会出现，而且没法复现。一次算完、一个时刻、一份快照。

把它放在 CLI 上（supercloud.py snapshot）而不是只给 Qt 用：
  排障时能直接 `python supercloud.py snapshot` 看 json，也能贴进工单。
  界面只是这份 JSON 的另一种呈现，不是第二套真源。

明确不做的事：
  · 不把令牌明文放进快照（界面显示打码值；要看明文走 CLI tokens）。
  · 不猜任何东西：每个字段都来自既有模块的返回值，本文件只做组装。
"""

import time

from . import paths
from . import config as cfgmod
from . import proc as procmod
from . import health as healthmod
from . import doctor as doctormod
from . import setup as setupmod
from . import pairing as pairingmod
from . import instance_urls as iumod


def _tail(path, n=200):
    try:
        with open(path, "r", encoding="utf-8", errors="replace") as f:
            lines = f.readlines()
    except OSError:
        return ""
    return "".join(lines[-n:])


def _int(v, default=0):
    """配置里的数值一律规整成 int。

    QML 拿到 NaN 会在 Qt 的 qCheckedFPConversionToInteger 里断言
    （ASSERT: !std::isnan(value)），表现是窗口起不来且没有任何可读错误。
    JSON 不会出现 NaN，但配置文件被人手写坏时 float('nan') 会通过，
    所以这里统一挡一道。
    """
    try:
        n = int(v)
        return n if n == n else default
    except (TypeError, ValueError, OverflowError):
        return default


def build(log_lines: int = 200) -> dict:
    cfg = cfgmod.load()
    net = cfg.get("network") or {}
    con = cfg.get("console") or {}
    toks = cfg.get("tokens") or {}

    pub = iumod.normalize_base(str(net.get("publicBase") or ""))
    st = procmod.cloud_status()

    probe = {"ok": False, "checks": []}
    if st.get("running"):
        probe = healthmod.probe_cloud(cfg)

    doc = doctormod.run(cfg)
    sp = setupmod.status()
    items = pairingmod.listing()
    summ = pairingmod.summary()
    from . import backup as backupmod
    baks = backupmod.list_backups()

    return {
        "generatedAt": time.strftime("%Y-%m-%dT%H:%M:%S"),
        "site": {
            "name": str((cfg.get("site") or {}).get("name") or ""),
            "schoolName": str((cfg.get("site") or {}).get("schoolName") or ""),
        },
        "network": {
            "bindHost": str(net.get("bindHost") or ""),
            "bindPort": _int(net.get("bindPort"), 0),
            "publicBase": pub,
            "behindProxy": bool(net.get("behindProxy")),
            "agentWsUrl": iumod.agent_ws_url(pub),
            "viewerWsUrl": iumod.viewer_ws_url(pub),
            "isVendorBase": iumod.is_vendor_base(pub),
        },
        "console": {
            "bindHost": str(con.get("bindHost") or ""),
            "port": _int(con.get("port"), 0),
        },
        "tls": {k: (bool(v) if isinstance(v, bool) else v)
                for k, v in (cfg.get("tls") or {}).items()},
        "relay": {k: (bool(v) if isinstance(v, bool) else v)
                  for k, v in (cfg.get("relay") or {}).items()},
        "backup": {k: (bool(v) if isinstance(v, bool) else v)
                   for k, v in (cfg.get("backup") or {}).items()},
        "backups": baks,
        "cloud": st,
        "probe": {
            "ok": bool(probe.get("ok")),
            "checks": [
                {"name": c.get("name", ""), "ok": bool(c.get("ok")), "detail": c.get("detail", "")}
                for c in (probe.get("checks") or [])
            ],
        },
        "doctor": {
            "ok": bool(doc.get("ok")),
            "errors": int(doc.get("errors") or 0),
            "warnings": int(doc.get("warnings") or 0),
            "checks": [
                {
                    "name": c.get("name", ""),
                    "level": c.get("level", "info"),
                    "ok": bool(c.get("ok")),
                    "detail": c.get("detail", ""),
                    "fix": c.get("fix", ""),
                }
                for c in (doc.get("checks") or [])
            ],
        },
        "setup": sp,
        # 令牌只给打码值与长度：界面要能显示"已配置/未配置"，不需要明文
        "tokens": {
            k: {"masked": ("•" * 8 if v else ""), "length": len(str(v or ""))}
            for k, v in toks.items()
        },
        "enroll": {"summary": summ, "items": items},
        "logs": {"cloud": _tail(paths.CLOUD_LOG, log_lines)},
        "root": str(paths.ROOT),
        "version": __import__("supercloud").__version__,
    }
