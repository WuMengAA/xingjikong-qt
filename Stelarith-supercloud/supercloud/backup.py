"""备份：把 data/ 下的库与流水打成一个加密包，可选再复制一份到别的盘。

为什么复用根仓 scripts/backup-vault.mjs 而不重写：
那份脚本已经有 33 条断言守着（encrypt / 错口令 / 篡改 / header 摘要 / 保留策略），
重写一遍等于造第二套真源，而且新的一套没有断言。
"""

import json
import shutil
import subprocess
import time
from datetime import datetime
from pathlib import Path

from . import paths

# 要备份的文件名（相对 data/）。缺的不算失败 —— 新装实例本来就还没写数据。
CORE_FILES = (
    "instruction-queue.db",
    "class-dir.db",
    "class-room.db",
    "interact.db",
    "songkey.db",
    "events.log",
    "user-claims.json",
    "club-members.json",
    "test-whitelist.json",
)


def _vault_tool() -> Path:
    """备份脚本位置。随包分发时放在 app/scripts/，开发时回落到根仓。"""
    for cand in (paths.APP_DIR / "scripts" / "backup-vault.mjs",
                 paths.ROOT.parent / "scripts" / "backup-vault.mjs"):
        if cand.exists():
            return cand
    return None


def inventory() -> list:
    """列出当前 data/ 里有哪些可备份的东西（给界面显示"这次会备什么"）。"""
    out = []
    for name in CORE_FILES:
        p = paths.DATA_DIR / name
        if p.exists() and p.is_file():
            out.append({"name": name, "bytes": p.stat().st_size})
    return out


def run(cfg: dict, force_plain: bool = False) -> dict:
    """执行一次备份。返回 {ok, files, vault, remote, message}。"""
    items = inventory()
    if not items:
        return {"ok": False, "files": 0, "vault": "", "remote": "",
                "message": "data/ 里还没有可备份的文件（新装实例？）"}

    bcfg = cfg.get("backup", {})
    stamp = datetime.now().strftime("%Y%m%dT%H%M%S")
    stage = paths.BACKUP_DIR / ("stage-" + stamp)
    stage.mkdir(parents=True, exist_ok=True)

    copied = []
    for it in items:
        src = paths.DATA_DIR / it["name"]
        dst = stage / it["name"]
        try:
            shutil.copyfile(src, dst)
            copied.append(it["name"])
        except OSError as e:
            return {"ok": False, "files": len(copied), "vault": "", "remote": "",
                    "message": "复制 %s 失败：%s" % (it["name"], e)}

    manifest = {
        "createdAt": datetime.now().isoformat(timespec="seconds"),
        "files": [{"name": it["name"], "bytes": it["bytes"]} for it in items],
    }
    (stage / "manifest.json").write_text(
        json.dumps(manifest, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")

    vault_path = ""
    remote = ""
    want_encrypt = bool(bcfg.get("encrypt", True)) and not force_plain
    tool = _vault_tool()

    # ★ 加密开关是 true 但工具不在 ⇒ 明确失败，**绝不静默退回明文**。
    #   静默降级的后果是"以为加密了其实没有"，比备份失败更危险。
    if want_encrypt and not tool:
        shutil.rmtree(stage, ignore_errors=True)
        return {"ok": False, "files": len(copied), "vault": "", "remote": "",
                "message": "配置要求加密，但包内缺 app/scripts/backup-vault.mjs；"
                           "要么补文件，要么把 backup.encrypt 设为 false 再备份"}

    if want_encrypt and tool:
        key = str(cfg.get("tokens", {}).get("ticketSecret") or "")
        if not key:
            return {"ok": False, "files": len(copied), "vault": "", "remote": "",
                    "message": "没有可用的加密口令（tokens.ticketSecret 为空）"}
        cmd = [str(paths.node_exe()), str(tool),
               "--source", str(stage),
               "--vault-dir", str(paths.BACKUP_DIR),
               "--keep", str(int(bcfg.get("keep") or 30))]
        remote_dir = str(bcfg.get("remoteDir") or "").strip()
        if remote_dir:
            cmd += ["--remote-dir", remote_dir]
        env = dict(__import__("os").environ)
        env["BACKUP_VAULT_KEY"] = key
        try:
            # 输出重定向到文件，不用 PIPE（同 proc.py 的理由）
            logp = paths.LOGS_DIR / "backup.log"
            logp.parent.mkdir(parents=True, exist_ok=True)
            with open(logp, "a", encoding="utf-8") as lf:
                r = subprocess.run(cmd, capture_output=True, env=env, timeout=600)
                lf.write((r.stdout or b"").decode("utf-8", "replace"))
                lf.write((r.stderr or b"").decode("utf-8", "replace"))
        except Exception as e:
            return {"ok": False, "files": len(copied), "vault": "", "remote": "",
                    "message": "加密失败：%s" % e}
        if r.returncode != 0:
            return {"ok": False, "files": len(copied), "vault": "", "remote": "",
                    "message": "加密工具返回 %d，详情见 logs/backup.log" % r.returncode}
        vaults = sorted(paths.BACKUP_DIR.glob("vault-*.vault"))
        vault_path = str(vaults[-1]) if vaults else ""
        if remote_dir and vault_path:
            cand = Path(remote_dir) / Path(vault_path).name
            if cand.exists():
                remote = str(cand)
        shutil.rmtree(stage, ignore_errors=True)
    else:
        # 不加密时，staged 目录本身就是备份；改名成带时间戳的目录
        final = paths.BACKUP_DIR / ("plain-" + stamp)
        try:
            stage.rename(final)
        except OSError:
            final = stage
        shutil.make_archive(str(final), "zip", root_dir=str(final))
        vault_path = str(final) + ".zip"

    _prune(bcfg)
    return {"ok": True, "files": len(copied), "vault": vault_path, "remote": remote,
            "message": "已备份 %d 个文件" % len(copied)}


def _prune(bcfg: dict) -> None:
    """保留策略：只留最近 keep 份（明文 zip 与 .vault 一起算）。"""
    keep = int(bcfg.get("keep") or 30)
    plain = sorted(paths.BACKUP_DIR.glob("plain-*.zip"))
    for p in plain[:max(0, len(plain) - keep)]:
        try:
            p.unlink()
        except OSError:
            pass
        d = p.with_suffix("")
        if d.is_dir():
            shutil.rmtree(d, ignore_errors=True)


def list_backups() -> list:
    """已有备份清单（新的在前）。"""
    out = []
    for p in paths.BACKUP_DIR.iterdir() if paths.BACKUP_DIR.exists() else []:
        if not p.is_file():
            continue
        if p.suffix not in (".vault", ".zip"):
            continue
        st = p.stat()
        out.append({
            "name": p.name,
            "bytes": st.st_size,
            "mtime": datetime.fromtimestamp(st.st_mtime).isoformat(timespec="seconds"),
        })
    return sorted(out, key=lambda x: x["mtime"], reverse=True)

