"""进程管理：起、停、看、等。

为什么自己写而不调 subprocess.run(capture_output=True)：
**这是本文件最重要的一条教训**。云端会 fork 出 UDP/TCP 中继；
那些子进程继承 stdout，一旦用管道收输出，父进程永远等不到 EOF，
`subprocess.run` 会一直挂着（本仓库 PG 演练就踩过同一个坑）。
所以这里强制把输出重定向到**文件**，绝不用 PIPE。
"""

import json
import os
import subprocess
import sys
import time
from datetime import datetime
from pathlib import Path

from . import paths

CREATE_NO_WINDOW = 0x08000000 if sys.platform == "win32" else 0


def _popen(cmd, cwd, env, log_path: Path, err_path: Path = None):
    """起子进程，输出全部进文件（**不用 PIPE**，见模块注释）。"""
    log_path.parent.mkdir(parents=True, exist_ok=True)
    out = open(log_path, "a", encoding="utf-8", buffering=1)
    err = open(err_path or log_path, "a", encoding="utf-8", buffering=1) if err_path else out
    kwargs = {}
    if sys.platform == "win32":
        kwargs["creationflags"] = CREATE_NO_WINDOW
    return subprocess.Popen(cmd, cwd=str(cwd), env=env, stdout=out, stderr=err, **kwargs)


def read_state() -> dict:
    """读上次记下的 pid 等信息。坏文件按空处理（进程早没了，不值得为它崩）。"""
    if not paths.STATE_FILE.exists():
        return {}
    try:
        return json.loads(paths.STATE_FILE.read_text(encoding="utf-8"))
    except Exception:
        return {}


def write_state(data: dict) -> None:
    paths.CONFIG_DIR.mkdir(parents=True, exist_ok=True)
    body = json.dumps(data, ensure_ascii=False, indent=2) + "\n"
    tmp = paths.STATE_FILE.with_suffix(".json.tmp")
    tmp.write_text(body, encoding="utf-8", newline="\n")
    os.replace(tmp, paths.STATE_FILE)


def pid_alive(pid: int) -> bool:
    """判断 pid 还活着。Windows 用 OpenProcess，POSIX 用 0 号信号。

    注意不能只 os.kill(pid, 0) 就完事：Windows 上 pid 会被复用，
    一个已死的 pid 可能被别的进程占用，误判成"云端还在跑"。
    所以还要核对进程名。
    """
    if not pid or pid <= 0:
        return False
    if sys.platform == "win32":
        try:
            import ctypes
            from ctypes import wintypes
            PROCESS_QUERY_LIMITED = 0x1000
            h = ctypes.windll.kernel32.OpenProcess(PROCESS_QUERY_LIMITED, False, pid)
            if not h:
                return False
            try:
                buf = ctypes.create_unicode_buffer(260)
                size = wintypes.DWORD(260)
                if ctypes.windll.kernel32.QueryFullProcessImageNameW(h, 0, buf, ctypes.byref(size)):
                    return "node" in buf.value.lower()
                return True
            finally:
                ctypes.windll.kernel32.CloseHandle(h)
        except Exception:
            return False
    try:
        os.kill(pid, 0)
        return True
    except OSError:
        return False


def build_env(cfg: dict, extra: dict = None) -> dict:
    """构造云端进程的环境。

    刻意**不继承整个 os.environ**：宿主机上可能有 CLOUD_WS_PORT 之类的残留，
    静默覆盖配置文件里的值。只传最小集合 + 我们翻译出来的 CLOUD_*。
    """
    from .config import to_env
    keep = ("PATH", "SYSTEMROOT", "SystemRoot", "TEMP", "TMP", "USERPROFILE",
            "LOCALAPPDATA", "APPDATA", "COMPUTERNAME", "NUMBER_OF_PROCESSORS")
    env = {k: os.environ[k] for k in keep if k in os.environ}
    env.setdefault("PATH", str(paths.RUNTIME_DIR))
    env["PATH"] = str(paths.RUNTIME_DIR) + os.pathsep + env.get("PATH", "")
    env.update(to_env(cfg))
    if extra:
        env.update(extra)
    env["NODE_ENV"] = "production"
    return env


def start_cloud(cfg: dict) -> dict:
    """启动云端。返回 {ok, pid, message}。已在跑则不重复起。"""
    st = read_state()
    if st.get("cloudPid") and pid_alive(int(st["cloudPid"])):
        return {"ok": True, "pid": int(st["cloudPid"]), "message": "已在运行"}

    node = paths.node_exe()
    entry = paths.cloud_entry()
    if not node.exists():
        return {"ok": False, "pid": 0, "message": "缺 runtime/node.exe，包不完整"}
    if not entry.exists():
        return {"ok": False, "pid": 0, "message": "缺 app/src/index.js，包不完整"}

    env = build_env(cfg)
    try:
        p = _popen([str(node), str(entry)], paths.APP_DIR, env,
                   paths.CLOUD_LOG, paths.CLOUD_ERR_LOG)
    except Exception as e:
        return {"ok": False, "pid": 0, "message": "启动失败：%s" % e}

    st.update({
        "cloudPid": p.pid,
        "cloudStartedAt": datetime.now().isoformat(timespec="seconds"),
        "bindPort": int(cfg.get("network", {}).get("bindPort") or 8788),
    })
    write_state(st)
    return {"ok": True, "pid": p.pid, "message": "已启动 pid=%d" % p.pid}


def stop_cloud(cfg: dict = None, timeout: float = 12.0) -> dict:
    """停云端。先礼后兵：terminate → 等 → kill。"""
    st = read_state()
    pid = int(st.get("cloudPid") or 0)
    if not pid or not pid_alive(pid):
        st.pop("cloudPid", None)
        write_state(st)
        return {"ok": True, "message": "本来就没在跑"}
    try:
        if sys.platform == "win32":
            # /T 连子进程一起收：云端会 fork 中继，只杀父会留孤儿占端口
            subprocess.run(["taskkill", "/PID", str(pid), "/T", "/F"],
                           capture_output=True, timeout=int(timeout))
        else:
            os.kill(pid, 15)
            t0 = time.time()
            while time.time() - t0 < timeout and pid_alive(pid):
                time.sleep(0.2)
            if pid_alive(pid):
                os.kill(pid, 9)
    except Exception as e:
        return {"ok": False, "message": "停止失败：%s" % e}
    st.pop("cloudPid", None)
    write_state(st)
    return {"ok": True, "message": "已停止 pid=%d" % pid}


def restart_cloud(cfg: dict) -> dict:
    stop_cloud(cfg)
    time.sleep(0.8)
    return start_cloud(cfg)


def cloud_status() -> dict:
    """运行时状态：跑没跑、pid、启动时间、日志尾巴。"""
    st = read_state()
    pid = int(st.get("cloudPid") or 0)
    alive = pid_alive(pid)
    return {
        "running": alive,
        "pid": pid if alive else 0,
        "startedAt": st.get("cloudStartedAt", "") if alive else "",
        "bindPort": st.get("bindPort", 0),
    }

