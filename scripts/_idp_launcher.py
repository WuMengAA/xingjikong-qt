# -*- coding: utf-8 -*-
"""Stelarith-idp 常驻启动器（计划任务调用，Session 0 无人值守）。

职责：
1. 从 dsh-vault 解密 idp_session_secret（内存中转，绝不落盘、绝不打印）。
2. 单实例守卫：8861 已有 HTTP 应答 -> 记日志并 exit 3（不抢端口）。
3. spawn node src/server.js，子进程 stdout/stderr 落 logs/child.log。
4. 自带循环：子进程退出 -> 退避 5s 重拉；health 连续失败 90s -> 杀子进程重拉。
5. logs/launcher.log 记启动器自身事件；两日志超 4MB 各滚动成 .1。

身份约束：必须能读 C:\\Users\\Administrator\\.dsh\\vault\\master.key
（ACL 仅 N7-20091211\\Administrator）。SYSTEM 读不了 -> 任务须以 Administrator
身份运行（S4U，不存密码、Session 0 非交互）。
"""
import importlib.util
import os
import subprocess
import sys
import time
import urllib.request

IDP_DIR = r"D:\Stelarith\Stelarith-xingjikong-qt\Stelarith-idp"
NODE = r"C:\Program Files\nodejs\node.exe"
VAULT_SCRIPT = r"D:\Stelarith\Stelarith-xingjikong-qt\Stelarith-cloud\scripts\vault.py"
DSH_VAULT = r"C:\Users\Administrator\.dsh\vault"
HOST = "127.0.0.1"
PORT = 8861
LOG_DIR = os.path.join(IDP_DIR, "logs")
LAUNCHER_LOG = os.path.join(LOG_DIR, "launcher.log")
CHILD_LOG = os.path.join(LOG_DIR, "child.log")
CHILD_PID = os.path.join(LOG_DIR, "child.pid")
LOG_CAP = 4 * 1024 * 1024
HEALTH_URL = "http://%s:%d/health" % (HOST, PORT)


def _roll(path: str) -> None:
    try:
        if os.path.exists(path) and os.path.getsize(path) > LOG_CAP:
            old = path + ".1"
            if os.path.exists(old):
                os.remove(old)
            os.replace(path, old)
    except OSError:
        pass


def log(msg: str) -> None:
    os.makedirs(LOG_DIR, exist_ok=True)
    _roll(LAUNCHER_LOG)
    line = "[%s] %s\n" % (time.strftime("%Y-%m-%d %H:%M:%S"), msg)
    with open(LAUNCHER_LOG, "a", encoding="utf-8") as f:
        f.write(line)


def load_secret() -> str:
    spec = importlib.util.spec_from_file_location("vaultmod", VAULT_SCRIPT)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    mod.vault_dir = lambda: DSH_VAULT
    key = mod.load_master_key()
    entries = mod.read_vault(key)
    if "idp_session_secret" not in entries:
        raise RuntimeError("vault 里没有 idp_session_secret")
    return mod.decrypt_value(key, entries["idp_session_secret"]).decode("ascii")


def health_ok() -> bool:
    try:
        req = urllib.request.Request(HEALTH_URL, method="GET")
        with urllib.request.urlopen(req, timeout=5) as r:
            return 200 <= r.status < 600  # 任意 HTTP 应答都算活（含 4xx/5xx）
    except Exception:
        return False


def spawn(secret: str) -> subprocess.Popen:
    env = dict(os.environ)
    env["IDP_HTTP_PORT"] = str(PORT)
    env["IDP_HTTP_HOST"] = HOST
    env["IDP_SESSION_SECRET"] = secret
    env["NODE_ENV"] = "production"
    _roll(CHILD_LOG)
    lf = open(CHILD_LOG, "ab")
    p = subprocess.Popen(
        [NODE, os.path.join("src", "server.js")],
        cwd=IDP_DIR, env=env, stdout=lf, stderr=subprocess.STDOUT,
        creationflags=subprocess.CREATE_NO_WINDOW if hasattr(subprocess, "CREATE_NO_WINDOW") else 0,
    )
    with open(CHILD_PID, "w", encoding="ascii") as f:
        f.write(str(p.pid))
    return p


def main() -> int:
    os.makedirs(LOG_DIR, exist_ok=True)
    log("启动器进入（pid=%d）" % os.getpid())
    try:
        secret = load_secret()
    except Exception as e:
        log("读取 vault 失败：%r" % (e,))
        return 2
    if health_ok():
        log("8861 已有 HTTP 应答，单实例守卫：不重复启动")
        return 3

    child = None
    fail_since = None
    while True:
        if child is None:
            child = spawn(secret)
            log("spawn node pid=%d" % child.pid)
            fail_since = None
        rc = child.poll()
        if rc is not None:
            log("node 退出 rc=%s，5s 后重拉" % rc)
            child = None
            time.sleep(5)
            continue
        if health_ok():
            fail_since = None
        else:
            if fail_since is None:
                fail_since = time.time()
            elif time.time() - fail_since > 90:
                log("health 连续失败 90s，杀子进程重拉")
                try:
                    child.kill()
                except OSError:
                    pass
                child = None
                time.sleep(5)
                continue
        time.sleep(15)


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as e:  # 顶层兜底：任何异常都要进 launcher.log
        try:
            log("顶层异常：%r" % (e,))
        except Exception:
            pass
        raise
