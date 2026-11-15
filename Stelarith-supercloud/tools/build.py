#!/usr/bin/env python3
"""把超级云端组装成一个可分发目录（再压成 zip 就是运行包）。

全程 Python，不拼 shell（用户 m30311「不用cmd，用python」）。

关键决策：**node_modules 只装 ws**。
Stelarith-cloud 的唯一运行时依赖就是 ws（package.json 里也只有它）。
把整个开发用 node_modules 拷进去会把 100MB+ 的无用东西带给学校。
"""

import argparse
import json
import os
import shutil
import subprocess
import sys
import zipfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
PKG = HERE.parent
REPO = PKG.parent
CLOUD = REPO / "Stelarith-cloud"
DIST = PKG / "dist"

# 从云端复制什么（白名单，避免把他线 WIP 与运行时数据带进发行包）
CLOUD_DIRS = ("src", "docs")
CLOUD_FILES = ("package.json", "README.md")
CLOUD_ASSET_SUBS = ("provision",)   # assets 下只带装机脚本，不带 1GB 安装包

# 绝不进包的路径片段
EXCLUDE_PARTS = (
    "__pycache__", ".git", "node_modules", "data", "backups", "logs",
    "_archive", "_bak_restart_", "build", "recordings", "tests",
    ".pytest_cache", "dist",
)


def log(msg: str) -> None:
    print("[build] " + msg, flush=True)


def rmtree(p: Path) -> None:
    if p.exists():
        shutil.rmtree(p, ignore_errors=True)


def copy_tree(src: Path, dst: Path, skip=lambda rel: False) -> int:
    """拷目录，按 skip(相对路径) 过滤。返回拷贝文件数。"""
    n = 0
    if not src.exists():
        return 0
    for dirpath, dirnames, filenames in os.walk(src):
        rel_dir = Path(dirpath).relative_to(src)
        dirnames[:] = [d for d in dirnames if d not in EXCLUDE_PARTS and not d.startswith("_bak")]
        for name in filenames:
            rel = (rel_dir / name) if str(rel_dir) != "." else Path(name)
            if skip(rel):
                continue
            target = dst / rel
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(Path(dirpath) / name, target)
            n += 1
    return n


def stage_python_runtime(out: Path) -> None:
    """拷本机这份 Python 解释器（Windows 嵌入包）。

    为什么不下载官方 embeddable zip：版本要跟构建机一致，
    且 embeddable 包缺 tkinter/venv 等模块会让某些写法炸。
    直接拷当前解释器目录最稳，代价是体积略大。
    """
    src = Path(sys.executable).parent
    dst = out / "runtime" / "python"
    log("拷 Python 运行时：%s → %s" % (src, dst))
    n = 0
    dst.mkdir(parents=True, exist_ok=True)
    for item in src.iterdir():
        name = item.name.lower()
        if name in ("lib", "dlls", "tcl", "include", "libs", "site-packages"):
            continue
        if name.startswith("python") or name.endswith((".dll", ".pyd", ".exe")):
            shutil.copyfile(item, dst / item.name)
            n += 1
    # ★ DLLs/ 里的 C 扩展（_socket.pyd / _sqlite3.pyd / _ssl.pyd …）必须一起带，
    #   否则会出现「python.exe 能跑，import socket 就报 ModuleNotFoundError: _socket」。
    #   这是组装后实测踩到的，不是猜的。
    dlls = src / "DLLs"
    if dlls.exists():
        dll_dst = dst / "DLLs"
        dll_dst.mkdir(exist_ok=True)
        for item in dlls.iterdir():
            if item.is_file() and item.suffix.lower() in (".pyd", ".dll"):
                shutil.copyfile(item, dll_dst / item.name)
                n += 1
    # 标准库
    skill = src / "Lib"
    if skill.exists():
        libdst = dst / "Lib"
        for dirpath, dirnames, filenames in os.walk(skill):
            rel = Path(dirpath).relative_to(skill)
            dirnames[:] = [d for d in dirnames if d not in ("__pycache__", "test", "tests", "idlelib", "tkinter", "turtledemo")]
            for fname in filenames:
                if fname.endswith((".pyc", ".pyo")):
                    continue
                t = libdst / rel / fname
                t.parent.mkdir(parents=True, exist_ok=True)
                try:
                    shutil.copyfile(Path(dirpath) / fname, t)
                    n += 1
                except OSError:
                    pass
    log("  Python 文件 %d 个" % n)


def stage_node(out: Path, node_src: Path) -> None:
    """拷 node.exe。只拷可执行文件本体 —— 云端不需要 npm。"""
    dst = out / "runtime" / "node.exe"
    dst.parent.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(node_src, dst)
    log("拷 node.exe（%.1f MB）" % (dst.stat().st_size / 1048576))


def stage_cloud(out: Path) -> None:
    app = out / "app"
    total = 0
    for d in CLOUD_DIRS:
        src = CLOUD / d
        if not src.exists():
            log("警告：缺 %s" % src)
            continue
        n = copy_tree(src, app / d)
        log("  app/%s：%d 文件" % (d, n))
        total += n
    for f in CLOUD_FILES:
        src = CLOUD / f
        if src.exists():
            (app / f).parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(src, app / f)
            total += 1
    # assets：只带装机脚本与小清单
    for sub in CLOUD_ASSET_SUBS:
        src = CLOUD / "assets" / sub
        if src.exists():
            n = copy_tree(src, app / "assets" / sub)
            log("  app/assets/%s：%d 文件" % (sub, n))
            total += n
    # 备份加密工具：build 时一并带上，否则包内 encrypt=true 会静默退化成明文 zip
    vault_src = REPO / "scripts" / "backup-vault.mjs"
    if vault_src.exists():
        (app / "scripts").mkdir(parents=True, exist_ok=True)
        shutil.copyfile(vault_src, app / "scripts" / "backup-vault.mjs")
        total += 1
        log("  app/scripts/backup-vault.mjs")
    else:
        log("警告：缺 scripts/backup-vault.mjs，包内加密备份将不可用")

    for json_name in ("ota.json", "ota-stable.json", "ota-alpha.json", "ota-beta.json", "ota-rc.json"):
        src = CLOUD / json_name
        if src.exists():
            (app / json_name).parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(src, app / json_name)
            total += 1
    log("app/ 共 %d 个文件" % total)


def stage_deps(out: Path) -> None:
    """只装 ws。用 npm --prefix 装到目标，不拷开发机那一坨。"""
    app = out / "app"
    npm = REPO / "Stelarith-cloud" / "node_modules" / "ws"
    if npm.exists():
        dst = app / "node_modules" / "ws"
        n = copy_tree(npm, dst)
        log("  node_modules/ws：%d 文件（从已有安装复制）" % n)
    else:
        log("警告：本机没有 Stelarith-cloud/node_modules/ws，包内将缺依赖")


def stage_self(out: Path) -> None:
    """拷 supercloud 包本体 + console + 启动器。"""
    n = copy_tree(PKG / "supercloud", out / "supercloud")
    log("  supercloud/：%d 文件" % n)
    shutil.copyfile(PKG / "supercloud.py", out / "supercloud.py")
    (out / "console").mkdir(parents=True, exist_ok=True)
    shutil.copyfile(PKG / "console" / "console.html", out / "console" / "console.html")
    launcher = PKG / "launcher"
    if launcher.exists():
        n = copy_tree(launcher, out / "launcher")
        log("  launcher/：%d 文件" % n)


def write_manifest(out: Path, extra: dict) -> None:
    for name in ("README.md", "快速开始.txt"):
        src = PKG / name
        if src.exists():
            shutil.copyfile(src, out / name)
    manifest = {"product": "stelarith-supercloud", "schema": 1}
    manifest.update(extra)
    (out / "manifest.json").write_text(
        json.dumps(manifest, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


def make_zip(src: Path, dest: Path) -> Path:
    log("打包 %s …" % dest.name)
    if dest.exists():
        dest.unlink()
    with zipfile.ZipFile(dest, "w", zipfile.ZIP_DEFLATED, compresslevel=6) as z:
        for dirpath, dirnames, filenames in os.walk(src):
            dirnames[:] = [d for d in dirnames if d not in ("__pycache__",)]
            for name in filenames:
                full = Path(dirpath) / name
                rel = full.relative_to(src)
                z.write(full, rel.as_posix())
    log("完成：%s（%.1f MB）" % (dest, dest.stat().st_size / 1048576))
    return dest


def main() -> int:
    ap = argparse.ArgumentParser(description="组装星集控超级云端运行包")
    ap.add_argument("--node", default="C:/Program Files/nodejs/node.exe", help="node.exe 来源")
    ap.add_argument("--out", default="", help="输出目录（默认 dist/）")
    ap.add_argument("--skip-python", action="store_true", help="不带 Python 运行时")
    ap.add_argument("--zip", action="store_true", help="组装完同时压 zip")
    ap.add_argument("--name", default="stelarith-supercloud", help="输出目录名")
    args = ap.parse_args()

    node_src = Path(args.node)
    if not node_src.exists():
        log("找不到 node.exe：%s" % node_src)
        return 1
    if not (CLOUD / "src" / "index.js").exists():
        log("找不到云端源码：%s" % (CLOUD / "src" / "index.js"))
        return 1

    out_root = Path(args.out) if args.out else DIST
    out = out_root / args.name
    log("输出目录：%s" % out)
    rmtree(out)
    out.mkdir(parents=True, exist_ok=True)

    stage_cloud(out)
    stage_deps(out)
    stage_self(out)
    stage_node(out, node_src)
    if not args.skip_python:
        stage_python_runtime(out)

    # 预建空目录（用户解压后就能直接用，不用先手动建）
    for d in ("config", "data", "logs", "backups", "certs"):
        (out / d).mkdir(parents=True, exist_ok=True)

    write_manifest(out, {
        "builtAt": __import__("datetime").datetime.now().isoformat(timespec="seconds"),
        "nodeVersion": subprocess.run([str(node_src), "-v"], capture_output=True,
                                      text=True).stdout.strip(),
        "pythonBundled": not args.skip_python,
    })

    total = sum(f.stat().st_size for f in out.rglob("*") if f.is_file())
    count = sum(1 for f in out.rglob("*") if f.is_file())
    log("组装完成：%d 文件 / %.1f MB" % (count, total / 1048576))

    if args.zip:
        make_zip(out, out_root / (args.name + ".zip"))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

