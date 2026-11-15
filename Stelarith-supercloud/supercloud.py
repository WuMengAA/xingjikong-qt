"""超级云端入口：python supercloud.py <命令>。

这个薄壳存在的理由：包根直接可跑，不需要 pip install、不需要设置 PYTHONPATH。
"""

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

from supercloud.cli import main  # noqa: E402

if __name__ == "__main__":
    sys.exit(main())

