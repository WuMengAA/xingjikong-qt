"""令牌生成：只用标准库 secrets，不自己搓随机数。

为什么统一在这里生成：云端要四把令牌（设备 / 管理端 / 票据密钥 / 控制台），
每把用途不同、长度要求不同。散在四处生成必然出现"某一把忘了换默认值"。
"""

import secrets
import string

# 运维要手抄的字符一律剔除：0/O、1/l/I 在打印小票和贴纸上分不出来。
_SAFE = string.ascii_letters.replace("O", "").replace("l", "").replace("I", "") + string.digits.replace("0", "").replace("1", "")


def token(nbytes: int = 32) -> str:
    """URL 安全的长令牌（默认 32 字节 = 43 字符），给机器用。"""
    return secrets.token_urlsafe(nbytes)


def human_code(length: int = 16) -> str:
    """人能抄的短码（去掉了易混字符），给"手填一次"的场景用。"""
    return "".join(secrets.choice(_SAFE) for _ in range(length))


def is_weak(value: str) -> bool:
    """判断一个值是否弱到不该出现在生产（doctor 与 --strict 都用它）。"""
    if not value or len(value) < 16:
        return True
    low = value.lower()
    for bad in ("dev-", "changeme", "password", "example", "test-token", "123456"):
        if low.startswith(bad) or bad in low:
            return True
    return False


def generate_set() -> dict:
    """一次生成整套令牌。四把互相独立，绝不复用。"""
    return {
        "deviceToken": token(24),      # 被控端 STE_QT_WS_TOKEN
        "adminToken": token(32),       # 管理端 / 控制台手敲
        "ticketSecret": token(24),     # 站点票据签名密钥
        "consoleToken": human_code(20),  # 控制台登录（人要抄）
    }

