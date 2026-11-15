"""目录布局：所有路径都从包根推出来，不依赖 cwd。

为什么强调"不依赖 cwd"：Windows 上计划任务 / 快捷方式 / 双击 三种启动方式
的 cwd 各不相同。任何一处写 os.getcwd() 都会在第三种方式下炸。
"""

from pathlib import Path

# 包根 = supercloud/ 的上一级（解压出来的那个目录）
ROOT = Path(__file__).resolve().parent.parent

# ── 随包分发、只读 ────────────────────────────────────────────────
RUNTIME_DIR = ROOT / "runtime"          # node.exe
APP_DIR = ROOT / "app"                  # Stelarith-cloud 的副本
CONSOLE_DIR = ROOT / "console"          # console.html 与静态资源
LAUNCHER_DIR = ROOT / "launcher"        # .vbs / .ps1 启动器

# ── 运行期生成、可写 ──────────────────────────────────────────────
CONFIG_DIR = ROOT / "config"
DATA_DIR = ROOT / "data"
LOGS_DIR = ROOT / "logs"
BACKUP_DIR = ROOT / "backups"
CERTS_DIR = ROOT / "certs"

CONFIG_FILE = CONFIG_DIR / "supercloud.json"
ENV_FILE = CONFIG_DIR / "cloud.env"
STATE_FILE = CONFIG_DIR / "state.json"

CLOUD_LOG = LOGS_DIR / "cloud-service.log"
CLOUD_ERR_LOG = LOGS_DIR / "cloud-service.err.log"
CONSOLE_LOG = LOGS_DIR / "console.log"


def node_exe() -> Path:
    """自带 node 的路径。Windows 是 node.exe，其它平台留出扩展位。"""
    return RUNTIME_DIR / "node.exe"


def cloud_entry() -> Path:
    """云端入口脚本。"""
    return APP_DIR / "src" / "index.js"


def ensure_dirs() -> None:
    """建齐所有可写目录。幂等。"""
    for d in (CONFIG_DIR, DATA_DIR, LOGS_DIR, BACKUP_DIR, CERTS_DIR):
        d.mkdir(parents=True, exist_ok=True)


def is_installed() -> bool:
    """包是否完整：运行时 + 应用 + 控制台三样都在。"""
    return node_exe().exists() and cloud_entry().exists() and (CONSOLE_DIR / "console.html").exists()


def missing_parts() -> list:
    """列出缺什么，给 doctor 用。空列表 = 完整。"""
    out = []
    if not node_exe().exists():
        out.append("runtime/node.exe")
    if not cloud_entry().exists():
        out.append("app/src/index.js")
    if not (CONSOLE_DIR / "console.html").exists():
        out.append("console/console.html")
    return out

