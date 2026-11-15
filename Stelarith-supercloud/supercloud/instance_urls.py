"""对外地址的推导：唯一真源。

为什么单独一个文件：云端源码里已经有一份 wsUrlOf（src/instance.js），
但那是**被服务的那个进程**算的。控制台要生成装机信封时，如果不复用同一套规则，
就会出现"控制台说 wss://a/ws/agent，实际设备连的是 ws://b/ws/agent"的错位——
这类错位的表现是设备永远离线，且日志里看不出谁写错了。

所以规则写在这里一次，云端的 instance.js 与本模块必须逐条对齐：
  · 空 → 空串（fail-closed：不猜任何外部地址）
  · https → wss，http → ws（agent 是 WS 客户端，给它 http 地址会握手失败）
  · 结尾斜杠一律去掉（否则拼出 //ws/agent）
"""


def normalize_base(base: str) -> str:
    b = str(base or "").strip()
    while b.endswith("/"):
        b = b[:-1]
    if not b:
        return ""
    low = b.lower()
    if not (low.startswith("http://") or low.startswith("https://")):
        return ""
    # 只允许 协议://主机[:端口]，不允许带路径：带路径会让所有派生地址错位
    rest = b.split("://", 1)[1]
    if "/" in rest or "?" in rest or "#" in rest:
        return ""
    return b


def ws_url_of(base: str, path: str) -> str:
    b = normalize_base(base)
    if not b:
        return ""
    scheme = "wss" if b.lower().startswith("https://") else "ws"
    host = b.split("://", 1)[1]
    if not path.startswith("/"):
        path = "/" + path
    return scheme + "://" + host + path


def agent_ws_url(base: str) -> str:
    return ws_url_of(base, "/ws/agent")


def viewer_ws_url(base: str) -> str:
    return ws_url_of(base, "/ws/viewer")


def http_url_of(base: str, path: str) -> str:
    b = normalize_base(base)
    if not b:
        return ""
    if not path.startswith("/"):
        path = "/" + path
    return b + path


VENDOR_HOST_SUFFIX = "245959623.xyz"


def is_vendor_base(base: str) -> bool:
    """严格判据：这个对外地址是不是仍指向本项目官方域名。

    白板包交出去之后，如果运维把 publicBase 填成我方域名，等于把别人的设备
    接到我们的云端上。控制台要能一眼把这个标出来。
    """
    b = normalize_base(base)
    if not b:
        return False
    host = b.split("://", 1)[1].split(":")[0].lower()
    return host == VENDOR_HOST_SUFFIX or host.endswith("." + VENDOR_HOST_SUFFIX)
