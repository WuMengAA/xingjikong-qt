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
# 白板模式（--blank）：交出去的是「一套能自己搭起来的系统」，不是我们的实例。
# 差别只有三件：不带内部 docs、不带我们的 OTA 历史清单、把厂商域名从脚本文案里换掉。
# 注意 src/ 必须带 —— Node 直接跑源码，没有可剥离的编译产物；
# 所谓「不开源我们的数据与包体」，指的是 data/、assets/pkg 里的安装包、
# 以及 ota-builds.json 这种带我们发版记录的运行期数据，而不是运行代码本身。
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


def stage_desktop(out: Path) -> None:
    """把桌面控制台的 exe 与它真正需要的 Qt 运行时拷进包。

    依赖清单来自 windeployqt --list relative 的实测输出，不是猜的：
    第一版只带六个 dll + qwindows.dll，离屏自检立刻报
    module "QtQuick" is not installed —— QML 模块是独立的 dll/qmldir，
    光有 Qt6Quick.dll 并不等于装了 import QtQuick 2.15 这个模块。
    """
    desktop_build = PKG / "desktop" / "build"
    exe = desktop_build / "stelarith-console.exe"
    if not exe.exists():
        raise SystemExit("[build] 缺 desktop/build/stelarith-console.exe：先按 desktop/README.md 构建桌面控制台")
    dst = out / "desktop"
    dst.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(exe, dst / "stelarith-console.exe")
    n = 1
    qt_root = Path("D:/QTqwq/6.12.0/msvc2022_64")
    qt_bin = qt_root / "bin"
    for dll in ("Qt6Core.dll", "Qt6Gui.dll", "Qt6Qml.dll", "Qt6Quick.dll",
                "Qt6Network.dll", "Qt6OpenGL.dll", "Qt6QmlMeta.dll",
                "Qt6QmlModels.dll", "Qt6QmlWorkerScript.dll", "Qt6Svg.dll"):
        src = qt_bin / dll
        if src.exists():
            shutil.copyfile(src, dst / dll)
            n += 1
    qml_modules = [
        "QtQuick/qmldir", "QtQuick/plugins.qmltypes", "QtQuick/qtquick2plugin.dll",
        "QtQml/qmldir", "QtQml/plugins.qmltypes", "QtQml/qmlplugin.dll",
        "QML/qmldir", "QML/plugins.qmltypes",
        "QtQml/Models/qmldir", "QtQml/Models/plugins.qmltypes", "QtQml/Models/modelsplugin.dll",
        "QtQml/WorkerScript/qmldir", "QtQml/WorkerScript/plugins.qmltypes",
        "QtQml/WorkerScript/workerscriptplugin.dll",
        "QtQuick/Window/qmldir", "QtQuick/Window/quickwindow.qmltypes",
        "QtQuick/Window/quickwindowplugin.dll",
    ]
    for rel in qml_modules:
        src = qt_root / "qml" / rel
        if not src.exists():
            continue
        target = dst / "qml" / rel
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(src, target)
        n += 1
    for plug_name in ("qwindows.dll", "qoffscreen.dll"):
        src = qt_root / "plugins" / "platforms" / plug_name
        if src.exists():
            (dst / "platforms").mkdir(parents=True, exist_ok=True)
            shutil.copyfile(src, dst / "platforms" / plug_name)
            n += 1
    # arc/ 的 ArcIcon 用 data:image/svg+xml;utf8,... 当 Image source，
    # Qt 必须带 imageformats/qsvg.dll 才能解码；少了就刷一屏
    # "Unsupported image format" 且所有图标空白（真 GUI 实测抓到）。
    for rel in ("imageformats/qsvg.dll", "imageformats/qico.dll",
                "imageformats/qjpeg.dll", "imageformats/qgif.dll"):
        src = qt_root / "plugins" / rel
        if src.exists():
            target = dst / rel
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(src, target)
            n += 1
    # 插件搜路径：默认 Qt 在 exe 同目录的 plugins/ 下找，我们的布局是
    # exe 同目录直接放 platforms/ imageformats/，所以要显式指出来。
    # 这一步在 C++ 里做（main.cpp 的 addLibraryPath），这里只管拷文件。
    # 源码随包带一份：qrc 已把 .qml/.js 编进 exe，这里不是运行期依赖，
    # 而是给人排障/对照用的（verify.py 会断言 ArcAdminApp 接法确在里面）。
    src_pages = PKG / "desktop" / "qml" / "pages"
    src_root = PKG / "desktop" / "qml"
    (dst / "src-qml").mkdir(parents=True, exist_ok=True)
    for f in ("Main.qml", "Shell.qml"):
        p = src_root / f
        if p.exists():
            shutil.copyfile(p, dst / "src-qml" / f)
            n += 1
    if src_pages.exists():
        (dst / "src-qml" / "pages").mkdir(parents=True, exist_ok=True)
        for p in sorted(src_pages.iterdir()):
            if p.is_file() and p.suffix.lower() in (".qml", ".js"):
                shutil.copyfile(p, dst / "src-qml" / "pages" / p.name)
                n += 1
    log("  desktop/：%d 文件（控制台 exe + Qt 运行时 + QML 模块）" % n)


def stage_node(out: Path, node_src: Path) -> None:
    """拷 node.exe。只拷可执行文件本体 —— 云端不需要 npm。"""
    dst = out / "runtime" / "node.exe"
    dst.parent.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(node_src, dst)
    log("拷 node.exe（%.1f MB）" % (dst.stat().st_size / 1048576))


def stage_cloud(out: Path, blank: bool = False) -> None:
    app = out / "app"
    total = 0
    dirs = tuple(d for d in CLOUD_DIRS if not (blank and d == "docs"))
    for d in dirs:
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
    if blank:
        # 白板包不能让装机脚本里带着我们的域名当默认值：
        # 那会让别人照抄一份直接把设备接到我们这套云端上。
        total += _scrub_vendor(app / "assets")
    # 备份加密工具：build 时一并带上，否则包内 encrypt=true 会静默退化成明文 zip
    vault_src = REPO / "scripts" / "backup-vault.mjs"
    if vault_src.exists():
        (app / "scripts").mkdir(parents=True, exist_ok=True)
        shutil.copyfile(vault_src, app / "scripts" / "backup-vault.mjs")
        total += 1
        log("  app/scripts/backup-vault.mjs")
    else:
        log("警告：缺 scripts/backup-vault.mjs，包内加密备份将不可用")

    if blank:
        # 白板包：OTA 清单必须是空的。照抄我们的 ota.json 会让别人那套设备的
        # 被控端自动更新到**我们的**发行版 —— 那不是白板，那是把我们的产线接给别人。
        for json_name in ("ota.json", "ota-stable.json", "ota-alpha.json",
                          "ota-beta.json", "ota-rc.json"):
            write_empty_ota(app / json_name)
            total += 1
        log("  OTA 清单：已置空（白板包不带我们的发版记录）")
        if blank_voicehub(app / "src" / "voicehub-sources.js"):
            log("  外部广播站默认地址：已改为占位符")
        total += _scrub_vendor(app / "src")
        blank_readme(app)
    else:
        for json_name in ("ota.json", "ota-stable.json", "ota-alpha.json", "ota-beta.json", "ota-rc.json"):
            src = CLOUD / json_name
            if src.exists():
                (app / json_name).parent.mkdir(parents=True, exist_ok=True)
                shutil.copyfile(src, app / json_name)
                total += 1
    log("app/ 共 %d 个文件" % total)


BLANK_README = (PKG / "launcher" / "BLANK-README.md").read_text(encoding="utf-8")

VENDOR_HOST = "245959623.xyz"
BLANK_PLACEHOLDER = "https://your-domain.example"


def _scrub_vendor(root: Path) -> int:
    """把脚本/文档里残留的厂商域名换成占位符。返回改动文件数。

    只动文本文件里**明确的 URL 面**，不改代码逻辑：白板包要能跑起来，
    只是不该把别人默认指回我们这套云端。
    """
    n = 0
    if not root.exists():
        return 0
    for f in root.rglob("*"):
        if not f.is_file() or f.suffix.lower() not in (".ps1", ".bat", ".cmd", ".txt", ".md", ".json", ".js", ".mjs"):
            continue
        try:
            raw = f.read_text(encoding="utf-8")
        except (UnicodeDecodeError, OSError):
            continue
        if VENDOR_HOST not in raw:
            continue
        # 一次性把任何「带协议的我们域名」（含子域）都换掉。
        # 只认带协议的形态：instance.js 里 VENDOR_BASE_RE 的纯域名是**功能**
        # （用来拦住别人填我们的地址），换掉就把这道闸也拆了。
        import re as _re
        raw2 = _re.sub(r"https?://[A-Za-z0-9.\-]*" + _re.escape(VENDOR_HOST),
                       BLANK_PLACEHOLDER, raw)
        if raw2 == raw:
            continue
        f.write_text(raw2, encoding="utf-8", newline="")
        n += 1
    if n:
        log("  厂商域名擦除：%d 个文件" % n)
    return n


def write_empty_ota(path: Path) -> None:
    """写一份「没有任何版本」的 OTA 清单。

    形状必须与云端 ota.js 读的一致（products 里每项含 latest），
    否则云端会因为字段缺失报错，表现为 /api/public/ota 500。
    """
    path.parent.mkdir(parents=True, exist_ok=True)
    body = {
        "schema": 1,
        "generatedBy": "supercloud blank package",
        "products": {
            "agent": {"latest": None},
            "viewer": {"latest": None},
        },
    }
    path.write_text(json.dumps(body, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


def blank_voicehub(path: Path) -> bool:
    """白板包把「外部广播站」的默认地址换成占位符。

    为什么必须换：voicehub-sources.js 里默认主源是 Netlify、备源是我方
    music 子域。白板包交出去之后，别人那套实例的「正在播放 / 点歌」会
    默认把请求打到我们的服务上 —— 既不礼貌，也会让对方的对账对不上。
    换成占位符后拉取会失败并显示 unknown，这是**未配置**的诚实表现。
    """
    if not path.exists():
        return False
    raw = path.read_text(encoding="utf-8")
    a = "export const PRIMARY_BASE = " + "'https://voicehub-2026.netlify.app';"
    b = "export const FALLBACK_BASE = " + "'https://music.245959623.xyz';"
    if a not in raw and b not in raw:
        return False
    raw = raw.replace(a, "export const PRIMARY_BASE = " + "'https://your-music.example';")
    raw = raw.replace(b, "export const FALLBACK_BASE = " + "'';")
    path.write_text(raw, encoding="utf-8", newline="")
    return True


def blank_readme(out: Path) -> None:
    """白板包自带的说明。我们那份 README 里写满了我方域名与拓扑，不该随包出去。"""
    body = BLANK_README
    (out / "README.md").write_text(body, encoding="utf-8", newline="\n")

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
    ap.add_argument("--with-desktop", action="store_true",
                    help="同时打进桌面控制台（需先构建 desktop/build/stelarith-console.exe）")
    ap.add_argument("--blank", action="store_true",
                    help="白板模式：不带内部文档/我们的 OTA 历史/厂商域名，供别人自建")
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

    stage_cloud(out, blank=args.blank)
    stage_deps(out)
    stage_self(out)
    if args.with_desktop:
        stage_desktop(out)
    stage_node(out, node_src)
    if not args.skip_python:
        stage_python_runtime(out)

    # 预建空目录（用户解压后就能直接用，不用先手动建）
    for d in ("config", "data", "logs", "backups", "certs"):
        (out / d).mkdir(parents=True, exist_ok=True)

    write_manifest(out, {
        "blank": bool(args.blank),
        "withDesktop": bool(args.with_desktop),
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

