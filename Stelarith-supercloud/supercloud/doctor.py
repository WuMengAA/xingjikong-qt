"""体检：把"为什么起不来"变成一张能照着改的清单。

为什么单独一个模块：用户看到的现象永远是"双击没反应"或"打不开页面"，
而根因可能是缺文件、端口被占、令牌是默认值、配置写坏、证书路径错。
把这些判据集中在一处，避免散落在启动流程里各判一半。
"""

import os
import socket
import sys
from pathlib import Path

from . import paths
from . import config
from . import secrets as sec


def _port_taken(port: int, host: str = "0.0.0.0") -> bool:
    """端口能不能绑。比 connect 更准：绑不上才是真占用。"""
    import socket as _s
    s = _s.socket(_s.AF_INET, _s.SOCK_STREAM)
    try:
        if sys.platform == "win32":
            s.setsockopt(_s.SOL_SOCKET, _s.SO_EXCLUSIVEADDRUSE, 1)
        else:
            s.setsockopt(_s.SOL_SOCKET, _s.SO_REUSEADDR, 1)
        s.bind((_hosts(host), port))
        return False
    except OSError:
        return True
    finally:
        s.close()


def _hosts(h: str) -> str:
    h = (h or "").strip()
    return "127.0.0.1" if h in ("", "0.0.0.0", "::", "*") else h


def run(cfg: dict = None) -> dict:
    """返回 {ok, checks:[{name, level, detail, fix}]}。level: error / warn / info。"""
    cfg = cfg or config.load()
    checks = []

    def add(name, ok, detail, fix="", level=None):
        checks.append({
            "name": name,
            "level": ("info" if ok else (level or "error")),
            "ok": ok,
            "detail": detail,
            "fix": fix,
        })

    # ── 包完整性 ──
    miss = paths.missing_parts()
    add("包完整性", not miss,
        "齐全" if not miss else ("缺：" + "、".join(miss)),
        "重新解压完整压缩包，不要只拷一半")

    node = paths.node_exe()
    if node.exists():
        try:
            import subprocess
            r = subprocess.run([str(node), "-v"], capture_output=True, timeout=15)
            ver = (r.stdout or b"").decode("utf-8", "replace").strip()
            add("Node 运行时", r.returncode == 0 and ver.startswith("v"),
                ver or "无法执行", "包内 runtime/node.exe 损坏，请重新解压")
        except Exception as e:
            add("Node 运行时", False, "执行失败：%s" % e, "检查杀软是否拦截了 node.exe")

    # ── 配置 ──
    if not cfg.get("_exists"):
        add("配置文件", False,
            "config/supercloud.json 不存在（首次运行会自动生成）",
            "启动一次控制台，或点「保存并使用」生成", level="warn")
    else:
        warns = cfg.get("_warnings") or []
        add("配置文件", not warns, "可解析" if not warns else "；".join(warns),
            "修好 JSON 语法（常见：多了个逗号、中文引号）")

    problems = [p for p in config.validate(cfg) if "publicBase 为空" not in p]
    add("配置项校验", not problems,
        "全部通过" if not problems else "；".join(problems[:6]),
        "按提示逐条改 config/supercloud.json")

    # ── 端口 ──
    net = cfg.get("network", {})
    bind_port = int(net.get("bindPort") or 8788)
    bind_host = str(net.get("bindHost") or "0.0.0.0")
    taken = _port_taken(bind_port, bind_host)
    # 端口被占也可能是"我们自己已经在跑"，区分开
    from . import proc
    st = proc.cloud_status()
    if taken and st.get("running") and st.get("bindPort") == bind_port:
        add("主端口", True, "%d 被本实例占用（正常，服务在跑）" % bind_port)
    elif taken:
        add("主端口", False, "%d 已被别的进程占用" % bind_port,
            "改 network.bindPort，或先停掉占用它的进程（netstat -ano | findstr :%d）" % bind_port)
    else:
        add("主端口", True, "%d 可用" % bind_port)

    con = cfg.get("console", {})
    cport = int(con.get("port") or 8798)
    if cport != bind_port and _port_taken(cport, str(con.get("bindHost") or "127.0.0.1")):
        add("控制台端口", False, "%d 已被占用" % cport, "改 console.port")
    else:
        add("控制台端口", True, "%d 可用" % cport)

    # ── 令牌 ──
    toks = cfg.get("tokens", {})
    weak = [k for k, v in toks.items() if sec.is_weak(str(v or ""))]
    add("令牌强度", not weak,
        "四把令牌都已生成" if not weak else ("过弱或为空：" + "、".join(weak)),
        "点「重新生成令牌」——注意：换了设备令牌，所有教室机都要重新下发", level="warn")

    pub = str(net.get("publicBase") or "").strip()
    add("对外地址", bool(pub),
        pub or "未配置：装机包会拒绝生成（fail-closed，这是刻意的）",
        "填成 https://你的域名 或 http://你的IP:端口", level="warn")

    # ── 监听范围（暴露面）──
    # 0.0.0.0 本身不是错：教室里就是别的机器要能连进来。但它是"这台机器
    # 对内网完全敞开"的同义词，装到别人那儿必须让人看见这句话，而不是埋在配置里。
    if bind_host in ("0.0.0.0", "::", "*", ""):
        add("监听范围", False,
            "监听所有网卡（%s）：同网段的任何机器都能连这一台" % (bind_host or "默认"),
            "只想本机用就改成 127.0.0.1；要对外就用防火墙只放行端口 + 前面挂反代", level="warn")
    else:
        add("监听范围", True, "只监听 %s" % bind_host)

    # ── 数据目录可写 ──
    try:
        paths.ensure_dirs()
        probe = paths.DATA_DIR / ".write-probe"
        probe.write_text("ok", encoding="utf-8")
        probe.unlink()
        add("数据目录可写", True, str(paths.DATA_DIR))
    except Exception as e:
        add("数据目录可写", False, "写入失败：%s" % e,
            "目录权限不足，或被杀软锁定；换目录或加白名单")

    # ── 系统 ──
    add("操作系统", sys.platform == "win32",
        "%s / Python %s" % (sys.platform, sys.version.split()[0]),
        "本包为 Windows 设计；其它平台需自行替换 runtime/node", level="warn")

    errors = [c for c in checks if c["level"] == "error"]
    warns = [c for c in checks if c["level"] == "warn"]
    return {
        "ok": not errors,
        "checks": checks,
        "errors": len(errors),
        "warnings": len(warns),
        "root": str(paths.ROOT),
    }

