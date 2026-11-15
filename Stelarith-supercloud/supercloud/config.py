"""配置：一个 JSON 文件说清"这台机器上跑什么、绑哪、对外叫什么"。

设计取舍：
· 用 JSON 而不是 .env：需要嵌套（监听 / 对外 / 隧道三组地址要分开），.env 表达不了。
· 写盘一律**先写临时文件再替换**：断电时要么是旧的、要么是新的，不会写出半个文件。
· 读盘时做**形状校验 + 默认值补齐**：用户手工改坏一个字段不该让整个控制台起不来。
"""

import json
import os
import tempfile
from pathlib import Path

from . import paths
from . import secrets as sec

SCHEMA = 1

# ── 默认值：每一项都有"不改也能跑"的合理默认 ──────────────────────
DEFAULTS = {
    "schema": SCHEMA,
    "site": {
        "name": "星集控云端",
        "schoolName": "",
        "timezone": "Asia/Shanghai",
    },
    "network": {
        # bind = 本机监听地址；publicBase = 别人访问你时用的地址
        # 两者刻意分开：反代 / 隧道 / 内网穿透时它们不一样，混在一起必然错
        "bindHost": "0.0.0.0",
        "bindPort": 8788,
        "publicBase": "",          # 空 = 未配置，装机包会拒绝生成（fail-closed）
        "behindProxy": False,      # 有 nginx / 隧道时置 true
        "trustedProxies": [],      # 只在这些来源上信任 X-Forwarded-*
    },
    "tls": {
        "enabled": False,
        "mode": "files",           # files = 自带证书；proxy = 由反代终结
        "certFile": "",
        "keyFile": "",
    },
    "relay": {
        # 闪传中继：端口与主服务分开，可单独关
        "udpEnabled": True,
        "udpPort": 8789,
        "tcpEnabled": True,
        "tcpPort": 8790,
    },
    "tokens": {
        "deviceToken": "",
        "adminToken": "",
        "ticketSecret": "",
        "consoleToken": "",
    },
    "storage": {
        "dataDir": "data",
        "eventsMaxBytes": 10485760,
        "eventsKeepFiles": 3,
    },
    "backup": {
        "enabled": True,
        "intervalMinutes": 360,    # 6 小时
        "keep": 30,
        "encrypt": True,
        "remoteDir": "",           # 另一块盘 / 网络共享；空 = 只留本地
    },
    "console": {
        "enabled": True,
        # 8799 在本机实测被系统占用（bind 报 10048 但 netstat 看不到），
        # 换成 8798；用户仍可在控制台改。
        "port": 8798,
        "bindHost": "127.0.0.1",   # 默认只本机可访问，要远程自己改
    },
    "advanced": {
        "heartbeatTimeoutMs": 30000,
        "sweepIntervalMs": 5000,
        "protocolMode": "v1-compat",
    },
}

# 需要校验的端口字段（同一个数字用在两处就冲突）
PORT_FIELDS = (
    ("network", "bindPort"),
    ("relay", "udpPort"),
    ("relay", "tcpPort"),
    ("console", "port"),
)


def _deep_merge(base: dict, override: dict) -> dict:
    """把 override 叠到 base 上，深度合并；override 里没有的键保留默认。"""
    out = dict(base)
    for k, v in (override or {}).items():
        if isinstance(v, dict) and isinstance(out.get(k), dict):
            out[k] = _deep_merge(out[k], v)
        else:
            out[k] = v
    return out


def load() -> dict:
    """读配置。文件不存在 → 返回默认；文件坏 → 返回默认并在 _warnings 里记账。

    刻意不抛异常：控制台必须能起来告诉用户"你的配置坏了"，
    如果这里抛了，用户看到的是"双击没反应"。
    """
    warnings = []
    raw = {}
    if paths.CONFIG_FILE.exists():
        try:
            raw = json.loads(paths.CONFIG_FILE.read_text(encoding="utf-8-sig"))
            if not isinstance(raw, dict):
                warnings.append("配置文件顶层不是对象，已忽略")
                raw = {}
        except json.JSONDecodeError as e:
            warnings.append("配置文件不是合法 JSON（%s），已用默认值" % e)
            raw = {}
    cfg = _deep_merge(DEFAULTS, raw)
    cfg["_warnings"] = warnings
    cfg["_exists"] = paths.CONFIG_FILE.exists()
    return cfg


def save(cfg: dict) -> None:
    """原子写：先写同目录临时文件，再 os.replace 替换。

    为什么不用 write_text 直写：写到一半断电会留下截断的 JSON，
    下次启动就变成"配置坏了"。os.replace 在 Windows 上是原子的。
    """
    paths.CONFIG_DIR.mkdir(parents=True, exist_ok=True)
    clean = {k: v for k, v in cfg.items() if not k.startswith("_")}
    body = json.dumps(clean, ensure_ascii=False, indent=2, sort_keys=False) + "\n"
    fd, tmp = tempfile.mkstemp(dir=str(paths.CONFIG_DIR), prefix=".supercloud-", suffix=".tmp")
    try:
        with os.fdopen(fd, "w", encoding="utf-8", newline="\n") as f:
            f.write(body)
            f.flush()
            os.fsync(f.fileno())
        os.replace(tmp, paths.CONFIG_FILE)
    except Exception:
        try:
            os.unlink(tmp)
        except OSError:
            pass
        raise


def validate(cfg: dict) -> list:
    """返回问题清单（空 = 没问题）。不抛异常，让调用方决定是警告还是拒绝。

    校验只查"会真出事"的项：端口冲突、端口越界、公网地址形状、
    证书文件存在性。不查风格问题 —— 那是 review 的事，不是运行期的事。
    """
    problems = []

    seen = {}
    for section, key in PORT_FIELDS:
        val = cfg.get(section, {}).get(key)
        if not isinstance(val, int) or not (1 <= val <= 65535):
            problems.append("%s.%s 不是合法端口（1-65535），当前 %r" % (section, key, val))
            continue
        if val in seen:
            problems.append("%s.%s 与 %s.%s 撞端口 %d" % (section, key, seen[val][0], seen[val][1], val))
        else:
            seen[val] = (section, key)

    base = str(cfg.get("network", {}).get("publicBase", "")).strip()
    if base and not (base.startswith("http://") or base.startswith("https://")):
        problems.append("network.publicBase 必须以 http:// 或 https:// 开头，当前 %r" % base)
    if base.endswith("/"):
        problems.append("network.publicBase 结尾不要带 /（会和派生路径拼成 //）")

    tls = cfg.get("tls", {})
    if tls.get("enabled") and tls.get("mode") == "files":
        for key in ("certFile", "keyFile"):
            p = str(tls.get(key) or "").strip()
            if not p:
                problems.append("tls.%s 为空但 tls.enabled=true" % key)
            elif not Path(p).exists():
                problems.append("tls.%s 指向的文件不存在：%s" % (key, p))

    for key, val in (cfg.get("tokens") or {}).items():
        if sec.is_weak(str(val or "")):
            problems.append("tokens.%s 缺失或过弱（生产必须 ≥16 字符且非默认值）" % key)

    if not str(cfg.get("network", {}).get("publicBase", "")).strip():
        problems.append("network.publicBase 为空：本实例无法生成装机包（fail-closed，这是刻意的）")

    return problems


def ensure_tokens(cfg: dict) -> bool:
    """补齐空令牌。返回是否有改动（有改动调用方要 save）。"""
    changed = False
    gen = sec.generate_set()
    for k, v in gen.items():
        if not str(cfg.get("tokens", {}).get(k, "")).strip():
            cfg.setdefault("tokens", {})[k] = v
            changed = True
    return changed


def to_env(cfg: dict) -> dict:
    """把 JSON 配置翻译成云端认的 CLOUD_* 环境变量。

    这是**唯一**的翻译点。云端源码不认识 supercloud.json，
    它只认环境变量；所以转换必须集中在一处，否则两边会漂移。
    """
    net = cfg.get("network", {})
    relay = cfg.get("relay", {})
    tok = cfg.get("tokens", {})
    adv = cfg.get("advanced", {})
    storage = cfg.get("storage", {})
    data_dir = str(storage.get("dataDir") or "data")

    def in_data(name: str) -> str:
        return str(paths.DATA_DIR / name)

    env = {
        "CLOUD_WS_HOST": str(net.get("bindHost") or "0.0.0.0"),
        "CLOUD_WS_PORT": str(int(net.get("bindPort") or 8788)),
        "CLOUD_PUBLIC_BASE": str(net.get("publicBase") or "").rstrip("/"),
        "CLOUD_WS_TOKEN": str(tok.get("deviceToken") or ""),
        "CLOUD_VIEWER_TOKEN": str(tok.get("adminToken") or ""),
        "CLOUD_VIEWER_SECRET": str(tok.get("ticketSecret") or ""),
        "CLOUD_SUPERCONSOLE_TOKEN": str(tok.get("consoleToken") or ""),
        "CLOUD_PROTOCOL_MODE": str(adv.get("protocolMode") or "v1-compat"),
        "CLOUD_HEARTBEAT_TIMEOUT_MS": str(int(adv.get("heartbeatTimeoutMs") or 30000)),
        "CLOUD_SWEEP_INTERVAL_MS": str(int(adv.get("sweepIntervalMs") or 5000)),
        "CLOUD_EVENTS_MAX_BYTES": str(int(storage.get("eventsMaxBytes") or 10485760)),
        "CLOUD_EVENTS_KEEP_FILES": str(int(storage.get("eventsKeepFiles") or 3)),
        # 数据库与流水一律落在 data/，绝不用相对路径（否则 cwd 一变就换库）
        "CLOUD_EVENTS_FILE": in_data("events.log"),
        "CLOUD_QUEUE_DB_FILE": in_data("instruction-queue.db"),
        "CLOUD_CLASS_DIR_DB_FILE": in_data("class-dir.db"),
        "CLOUD_CLASS_ROOM_DB_FILE": in_data("class-room.db"),
        "CLOUD_INTERACT_DB_FILE": in_data("interact.db"),
        "CLOUD_TEST_WHITELIST_FILE": in_data("test-whitelist.json"),
        "CLOUD_CLUB_MEMBERS_FILE": in_data("club-members.json"),
        "CLOUD_CLUB_AUDIT_FILE": in_data("broadcast-club-audit.log"),
        "CLOUD_OTA_MANIFEST_FILE": in_data("ota.json"),
        # 下面三项原本硬编码在源码里（songkey 走 cwd、user-claims 走 app 根）：
        # 一体化包必须让它们落进 data/，否则升级覆盖 app/ 时数据被一起冲掉。
        "CLOUD_USER_CLAIMS_FILE": in_data("user-claims.json"),
        "STE_SONGKEY_DB": in_data("songkey.db"),
        "STE_SONGKEY_SECRET": str(tok.get("ticketSecret") or ""),
        "CLOUD_ASSETS_DIR": str(paths.APP_DIR / "assets"),
        "UDP_RELAY_HOST": str(relay.get("bindHost") or "0.0.0.0"),
        "UDP_RELAY_PORT": str(int(relay.get("udpPort") or 8789)),
        "TCP_RELAY_HOST": str(relay.get("bindHost") or "0.0.0.0"),
        "TCP_RELAY_PORT": str(int(relay.get("tcpPort") or 8790)),
        "UDP_RELAY_TOKEN": str(tok.get("deviceToken") or ""),
        "TCP_RELAY_TOKEN": str(tok.get("deviceToken") or ""),
    }
    if not relay.get("udpEnabled", True):
        env["UDP_RELAY_PORT"] = "0"    # 0 = 关闭（云端按此判据跳过监听）
    if not relay.get("tcpEnabled", True):
        env["TCP_RELAY_PORT"] = "0"
    return env


def write_env_file(cfg: dict) -> Path:
    """把翻译结果写成 config/cloud.env，给"手工直接跑 node"的场景留一条路。"""
    env = to_env(cfg)
    lines = ["# 由 supercloud 自动生成，请勿手改（改 config/supercloud.json 后点「应用」）", ""]
    for k in sorted(env):
        lines.append("%s=%s" % (k, env[k]))
    lines.append("")
    paths.CONFIG_DIR.mkdir(parents=True, exist_ok=True)
    paths.ENV_FILE.write_text("\n".join(lines), encoding="utf-8", newline="\n")
    return paths.ENV_FILE

