#!/usr/bin/env python
# -*- coding: utf-8 -*-
"""admin 构建（CMake configure + ninja，带 MSVC 环境）。

为什么需要它：本机 cl.exe / ninja / cmake 都不在 PATH，且 shell 里没有 MSVC 的
INCLUDE / LIB —— 直接 configure 会 C1083 找不到 <type_traits>，看着像 Qt 装坏了。
环境范式照抄 Stelarith-viewer-qt/scripts/_build_viewer.py 的 build_env()。

用法：
  python scripts/_build_admin.py            # 首次 configure + 增量编
  python scripts/_build_admin.py --reconfig  # 强制重跑 configure
"""
import os
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BUILD = os.path.join(ROOT, "build")
QT = r"D:\QTqwq\6.12.0\msvc2022_64"
CMAKE = r"D:\QTqwq\Tools\CMake_64\bin\cmake.exe"
NINJA = r"C:\Users\Administrator\.workbuddy\binaries\python\envs\default\Scripts\ninja.exe"
MSVC = r"C:\Program Files (x86)\Microsoft Visual Studio\18\BuildTools\VC\Tools\MSVC\14.51.36231"
SDK = r"C:\Program Files (x86)\Windows Kits\10"
SDKVER = "10.0.26100.0"


def build_env():
    env = dict(os.environ)
    env["LIB"] = ";".join([
        os.path.join(MSVC, "lib", "x64"),
        os.path.join(SDK, "lib", SDKVER, "ucrt", "x64"),
        os.path.join(SDK, "lib", SDKVER, "um", "x64"),
    ])
    env["INCLUDE"] = ";".join([
        os.path.join(MSVC, "include"),
        os.path.join(SDK, "include", SDKVER, "ucrt"),
        os.path.join(SDK, "include", SDKVER, "um"),
        os.path.join(SDK, "include", SDKVER, "shared"),
        os.path.join(SDK, "include", SDKVER, "winrt"),
        os.path.join(SDK, "include", SDKVER, "cppwinrt"),
    ])
    env["PATH"] = ";".join([
        os.path.join(QT, "bin"),
        os.path.join(MSVC, "bin", "Hostx64", "x64"),
        # 首次 configure 会跑 CMake 编译器自检 → link.exe 的 vs_link_exe 会调 rc.exe/mt.exe，
        # 这两个只在 SDK 的 bin/<ver>/x64 下。缺了会报 "rc ... failed / no such file or directory"。
        # 现有 _build_viewer.py 只做增量 ninja（不重新 configure）所以从没暴露这个缺口。
        os.path.join(SDK, "bin", SDKVER, "x64"),
        os.path.join(os.path.dirname(NINJA)),
        env.get("PATH", ""),
    ])
    return env


def main():
    env = build_env()
    cache = os.path.join(BUILD, "CMakeCache.txt")
    need_cfg = "--reconfig" in sys.argv or not os.path.exists(cache)
    if need_cfg:
        cfg = [
            CMAKE, "-S", ROOT, "-B", BUILD,
            "-G", "Ninja",
            "-DCMAKE_MAKE_PROGRAM=" + NINJA,
            "-DCMAKE_PREFIX_PATH=" + QT,
            "-DCMAKE_BUILD_TYPE=Debug",
        ]
        print("[cfg]", " ".join(cfg), flush=True)
        p = subprocess.run(cfg, env=env)
        if p.returncode != 0:
            return p.returncode
    # 全量 ninja（不带 target）：QtShadcn 是 qt_add_qml_module，除了 backing library
    # 还会生成一个 MODULE_LIBRARY「QtShadcnplugin.dll」，承载 ThemeManager /
    # IconRegistry 两个 QML_SINGLETON 的类型注册。只编 `admin` 单 target 时这个
    # plugin 不会被构建，qmldir 里 `optional plugin QtShadcnplugin` 找不到 ⇒
    # 运行时报 `module "QtShadcn" plugin "QtShadcnplugin" not found`（六页全空白）。
    # qtshadcn 作为子项目时 QTSHADCN_IS_TOPLEVEL=OFF，examples/tests 默认不编，
    # 所以全量 ninja 不会顺带编 showcase/ai-dashboard，成本可控。
    bld = [NINJA, "-C", BUILD, "-j", "4"]
    print("[bld]", " ".join(bld), flush=True)
    p = subprocess.run(bld, env=env)
    return p.returncode


if __name__ == "__main__":
    sys.exit(main())
