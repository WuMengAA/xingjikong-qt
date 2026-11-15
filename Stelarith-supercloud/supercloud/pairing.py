"""接入凭证：让"谁都能装"变成"凭证才能装"。

为什么需要它（用户 m31694 定调的「一刀切绑定初始化」）：
  一体化包交出去之后，云端并不知道会装到哪些机器上；教室机也不知道自己该连哪个云端。
  两边唯一的共同语言就是**一枚凭证**：由本实例签发，装机时带过去，装完核销。
  这样既不用在源码里写死任何学校的地址，也不用把设备令牌印在教程上满天飞。

三条硬约束：
  1. **凭证可以作废、可以限次、可以过期** —— 一条静态令牌传遍全网是最大的运维事故来源。
  2. **凭证只记账、不鉴权** —— 真正的鉴权仍在云端（CLOUD_WS_TOKEN）。本模块负责
     "这张纸发给了谁、还能用几次"，不负责"你能不能连"。越界就是第二套真源。
  3. **绝不把令牌写进日志** —— 凭证码本身也是钥匙，落日志等于公开。

状态一律现算（active / expired / usedup / revoked），不存 status 字段：
存状态就会出现"过了零点但 status 还是 active"的自相矛盾。
"""

import json
import os
import secrets as _pysecrets
import string
import tempfile
from datetime import datetime, timedelta, timezone
from pathlib import Path

from . import paths
from . import config as cfgmod
from . import secrets as sec

SCHEMA = 1

KIND_DEVICE = "device"      # 一台机器用一次
KIND_BATCH = "batch"        # 一个班/一间机房，多次可用

# 凭证码字符集：沿用 secrets 的易混字符剔除表（0/O、1/l/I 不出现）
_CODE_ALPHABET = (string.ascii_uppercase.replace("O", "").replace("I", "")
                  + string.digits.replace("0", "").replace("1", ""))


def store_file() -> Path:
    return paths.CONFIG_DIR / "enrollment.json"


def _now() -> datetime:
    return datetime.now(timezone.utc)


def _iso(dt: datetime) -> str:
    return dt.strftime("%Y-%m-%dT%H:%M:%SZ")


def _parse(s: str):
    try:
        return datetime.strptime(s, "%Y-%m-%dT%H:%M:%SZ").replace(tzinfo=timezone.utc)
    except Exception:
        return None


# ── 存储 ──────────────────────────────────────────────────────────
def load() -> dict:
    """读凭证库。坏文件按空处理：凭证库坏了不该让控制台起不来。"""
    f = store_file()
    if not f.exists():
        return {"schema": SCHEMA, "items": []}
    try:
        obj = json.loads(f.read_text(encoding="utf-8-sig"))
        if not isinstance(obj, dict) or not isinstance(obj.get("items"), list):
            return {"schema": SCHEMA, "items": []}
        obj.setdefault("schema", SCHEMA)
        return obj
    except Exception:
        return {"schema": SCHEMA, "items": []}


def save(db: dict) -> None:
    """原子写（同 config.save 的理由：断电不能留下半个文件）。"""
    paths.CONFIG_DIR.mkdir(parents=True, exist_ok=True)
    body = json.dumps(db, ensure_ascii=False, indent=2) + "\n"
    fd, tmp = tempfile.mkstemp(dir=str(paths.CONFIG_DIR), prefix=".enroll-", suffix=".tmp")
    try:
        with os.fdopen(fd, "w", encoding="utf-8", newline="\n") as f:
            f.write(body)
            f.flush()
            os.fsync(f.fileno())
        os.replace(tmp, store_file())
    except Exception:
        try:
            os.unlink(tmp)
        except OSError:
            pass
        raise


# ── 凭证码 ────────────────────────────────────────────────────────
def new_code(groups: int = 3, size: int = 4) -> str:
    """给人抄的凭证码，形如 `K7QM-3XPD-9RTW`。

    为什么用分组而不是一长串：这张码要印在贴纸上、抄在笔记本里、在教室机
    前面手敲。整串 24 位连着敲必错，分组后每个错只毁一组。
    """
    parts = []
    for _ in range(groups):
        parts.append("".join(_pysecrets.choice(_CODE_ALPHABET) for _ in range(size)))
    return "-".join(parts)


def normalize(code: str) -> str:
    """比较前归一：去掉空白与分隔符、统一大写。手敲的一定会带空格和大小写。"""
    return "".join(ch for ch in str(code or "").upper() if ch.isalnum())


# ── 状态 ──────────────────────────────────────────────────────────
def status_of(item: dict, now: datetime = None) -> str:
    now = now or _now()
    if item.get("revokedAt"):
        return "revoked"
    exp = _parse(item.get("expiresAt") or "")
    if exp and now > exp:
        return "expired"
    max_uses = int(item.get("maxUses") or 0)
    used = len(item.get("usedBy") or [])
    if max_uses > 0 and used >= max_uses:
        return "usedup"
    return "active"


def remain_of(item: dict) -> int:
    """还能用几次。0 = 不限次（batch 型默认），返回 -1 表示不限。"""
    max_uses = int(item.get("maxUses") or 0)
    if max_uses <= 0:
        return -1
    return max(0, max_uses - len(item.get("usedBy") or []))


# ── 签发 / 作废 ───────────────────────────────────────────────────
def issue(label: str, kind: str = KIND_DEVICE, max_uses: int = 1,
          ttl_hours: int = 72, note: str = "") -> dict:
    """签发一枚凭证。返回新条目（含明文 code）。

    ⚠️ 明文 code 只在**这一次**返回里有意义：库里存的就是它（凭证不是密码，
       它是"持有即通过"的一次性票据）。所以这里不存哈希 —— 存哈希就没法
       在界面上再看一次贴纸上的字，运维当天就会被逼着重新签发。
    """
    kind = kind if kind in (KIND_DEVICE, KIND_BATCH) else KIND_DEVICE
    label = str(label or "").strip()[:40] or "未命名"
    max_uses = max(0, int(max_uses or 0))
    ttl_hours = max(0, int(ttl_hours or 0))
    now = _now()
    item = {
        "id": "enr_" + _pysecrets.token_hex(6),
        "code": new_code(),
        "label": label,
        "kind": kind,
        "note": str(note or "")[:200],
        "maxUses": max_uses,
        "createdAt": _iso(now),
        "expiresAt": _iso(now + timedelta(hours=ttl_hours)) if ttl_hours else "",
        "revokedAt": "",
        "revokeReason": "",
        "usedBy": [],
    }
    db = load()
    # 撞码概率极低但不必赌：同库内重摇一次
    for _ in range(5):
        if not any(normalize(x.get("code")) == normalize(item["code"]) for x in db["items"]):
            break
        item["code"] = new_code()
    db["items"].append(item)
    save(db)
    return item


def revoke(item_id: str, reason: str = "") -> dict:
    """作废。不删条目 —— 删了就没法回答"这台机器当初是用哪张纸装的"。"""
    db = load()
    for it in db["items"]:
        if it.get("id") == item_id:
            if not it.get("revokedAt"):
                it["revokedAt"] = _iso(_now())
                it["revokeReason"] = str(reason or "")[:120]
                save(db)
            return {"ok": True, "message": "已作废 %s（%s）" % (it.get("label"), it["id"])}
    return {"ok": False, "message": "没有这条凭证：%s" % item_id}


def remove(item_id: str) -> dict:
    """彻底删除（知道自己在干什么才用：审计线会断）。"""
    db = load()
    before = len(db["items"])
    db["items"] = [x for x in db["items"] if x.get("id") != item_id]
    if len(db["items"]) == before:
        return {"ok": False, "message": "没有这条凭证：%s" % item_id}
    save(db)
    return {"ok": True, "message": "已删除 %s" % item_id}


def find(code: str):
    """按归一化码找条目。返回 (item, status) 或 (None, 'missing')。"""
    key = normalize(code)
    if not key:
        return None, "missing"
    for it in load()["items"]:
        if normalize(it.get("code")) == key:
            return it, status_of(it)
    return None, "missing"


# ── 核销（装机时调用）─────────────────────────────────────────────
def consume(code: str, uid: str, note: str = "") -> dict:
    """核销一次。返回 {ok, reason, item}。

    为什么核销要落在服务端：凭证的单次性只有在**签发方**记账才成立。
    如果靠客户端自律，一张纸就能装一整栋楼。
    """
    item, st = find(code)
    if item is None:
        return {"ok": False, "reason": "凭证不存在", "status": "missing", "item": None}
    if st == "revoked":
        return {"ok": False, "reason": "凭证已作废", "status": st, "item": item}
    if st == "expired":
        return {"ok": False, "reason": "凭证已过期（%s）" % item.get("expiresAt"), "status": st, "item": item}
    uid = str(uid or "").strip()
    if not uid:
        return {"ok": False, "reason": "缺少机器码", "status": st, "item": item}
    # ★ 顺序很关键：先判"这台机器是不是已经用过"，再判"次数够不够"。
    # 反过来的话，一张一机一用的凭证在重装时会被告知"已用完" —— 而它其实
    # 就是给这台机器的，重装是常态（换硬盘、重做系统），不该挡也不该扣。
    # 这个顺序是自检抓出来的：verify 里"同一台机器重复核销"那条先是 FAIL。
    if any(str(u.get("uid")) == uid for u in (item.get("usedBy") or [])):
        return {"ok": True, "reason": "这台机器已经用过这张凭证（不重复扣次数）",
                "status": st, "item": item, "repeat": True}
    if st == "usedup":
        return {"ok": False, "reason": "凭证已用完（上限 %d 次）" % int(item.get("maxUses") or 0),
                "status": st, "item": item}
    db = load()
    for it in db["items"]:
        if it.get("id") != item.get("id"):
            continue
        used = it.setdefault("usedBy", [])
        used.append({"uid": uid, "at": _iso(_now()), "note": str(note or "")[:120]})
        save(db)
        return {"ok": True, "reason": "核销成功", "status": status_of(it), "item": it}
    return {"ok": False, "reason": "记账失败", "status": st, "item": item}


# ── 汇总（控制台列表用）───────────────────────────────────────────
def listing(now: datetime = None) -> list:
    now = now or _now()
    out = []
    for it in load()["items"]:
        st = status_of(it, now)
        out.append({
            "id": it.get("id"),
            "code": it.get("code"),
            "label": it.get("label"),
            "kind": it.get("kind"),
            "note": it.get("note"),
            "maxUses": int(it.get("maxUses") or 0),
            "used": len(it.get("usedBy") or []),
            "remain": remain_of(it),
            "createdAt": it.get("createdAt"),
            "expiresAt": it.get("expiresAt"),
            "revokedAt": it.get("revokedAt"),
            "status": st,
            "usedBy": it.get("usedBy") or [],
        })
    # 还能用的排前面；同状态按签发时间倒序（新的在上）
    rank = {"active": 0, "usedup": 1, "expired": 2, "revoked": 3}
    out.sort(key=lambda x: (rank.get(x["status"], 9), str(x.get("createdAt") or "")), reverse=False)
    return out


def summary() -> dict:
    items = listing()
    return {
        "total": len(items),
        "active": sum(1 for x in items if x["status"] == "active"),
        "usedup": sum(1 for x in items if x["status"] == "usedup"),
        "expired": sum(1 for x in items if x["status"] == "expired"),
        "revoked": sum(1 for x in items if x["status"] == "revoked"),
        "devices": sum(x["used"] for x in items),
    }


# ── 交付物：装机信封 ──────────────────────────────────────────────
def join_payload(cfg: dict, code: str) -> dict:
    """把这枚凭证 + 本实例地址打成"装机信封"。

    这是「一刀切」的实质：**信封里同时有云端地址和设备令牌**，教室机拿一份就能装，
    不需要任何人手工去两台机器上对参数。代价是信封等同钥匙，所以下文每处都提醒。
    """
    from .instance_urls import agent_ws_url, viewer_ws_url  # 延迟导入避免环

    net = cfg.get("network", {})
    tok = cfg.get("tokens", {})
    pub = str(net.get("publicBase") or "").rstrip("/")
    return {
        "schema": 1,
        "product": "stelarith-agent",
        "code": code,
        "siteName": (cfg.get("site") or {}).get("name") or "",
        "schoolName": (cfg.get("site") or {}).get("schoolName") or "",
        "publicBase": pub,
        "agentWsUrl": agent_ws_url(pub),
        "viewerWsUrl": viewer_ws_url(pub),
        "deviceToken": str(tok.get("deviceToken") or ""),
        "generatedAt": _iso(_now()),
    }


def env_text(payload: dict, uid: str) -> str:
    """生成 agent.env 文本（容器一键落盘用）。

    只写必要项：多余的键会让"这台机器为什么连不上"多出十个可疑方向。
    """
    lines = [
        "# 星集控被控端配置（由超级云端按接入凭证生成）",
        "# ⚠️ 这个文件等同钥匙：含设备令牌，不要放在公共盘、不要进代码仓库。",
        "STE_QT_WS_URL=" + str(payload.get("agentWsUrl") or ""),
        "STE_QT_WS_TOKEN=" + str(payload.get("deviceToken") or ""),
        "STE_QT_UID=" + str(uid or ""),
        "STE_QT_HEARTBEAT_MS=10000",
        "",
    ]
    return "\n".join(lines)


def install_bat(payload: dict, uid: str) -> str:
    """生成纯 ASCII 的一键装机 bat。

    三条硬规矩（都是踩过的）：
      · **必须纯 ASCII**：cmd 按系统代码页读 bat，中文会变乱码并让 cmd 误判命令。
      · **CRLF 换行**：LF 的 bat 在部分环境里第一条命令会被吞。
      · **echo 里不放裸竖线**：cmd 会把它当管道，整行静默失败并以 255 退出。
    中文提示一律留给控制台页面，bat 里只用 [OK] / [!] 这种符号行。
    """
    q = '"'
    body = [
        "@echo off",
        "setlocal",
        "chcp 65001 >nul 2>nul",
        "title Stelarith Agent Installer",
        "echo [i] Stelarith agent installer",
        "echo [i] cloud: " + str(payload.get("agentWsUrl") or ""),
        "set DEST=%ProgramData%\\Stelarith",
        "if not exist " + q + "%DEST%" + q + " mkdir " + q + "%DEST%" + q,
        "if errorlevel 1 (echo [!] cannot create %DEST% & pause & exit /b 1)",
        "set ENVFILE=%DEST%\\agent.env",
        "echo # generated by supercloud enrollment> " + q + "%ENVFILE%" + q,
        "echo STE_QT_WS_URL=" + str(payload.get("agentWsUrl") or "") + ">> " + q + "%ENVFILE%" + q,
        "echo STE_QT_WS_TOKEN=" + str(payload.get("deviceToken") or "") + ">> " + q + "%ENVFILE%" + q,
        "echo STE_QT_UID=" + str(uid or "") + ">> " + q + "%ENVFILE%" + q,
        "echo STE_QT_HEARTBEAT_MS=10000>> " + q + "%ENVFILE%" + q,
        "if not exist " + q + "%ENVFILE%" + q + " (echo [!] cannot write agent.env & pause & exit /b 1)",
        "echo [OK] agent.env written: %ENVFILE%",
        "echo [i] now install the agent package, then start it.",
        "echo [i] the device will appear in the supercloud console when online.",
        "pause",
        "endlocal",
        "",
    ]
    return "\r\n".join(body)
