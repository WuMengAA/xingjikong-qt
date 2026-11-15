"""初始化引导：把"装好一套系统"从一篇文档变成一条有判据的路径。

为什么不是"向导点下一步就算完成"（用户 m31694 要的「绑定初始化系统」）：
  凡是靠人点"我配好了"的向导，都会在第三个学校那里失效 —— 因为没有人
  会回头看那份文档。所以这里每一步的 done **都由证据算出来**，不是记下来的：

    步 1 站点身份   done = site.name 非空
    步 2 对外地址   done = publicBase 形状合法 且 不是我方官方域名
    步 3 令牌       done = 四把令牌都非弱（≥16 字符、非默认值）
    步 4 服务自证   done = 云端真在跑 且 四项探测全过（不是"进程活着"）
    步 5 接入凭证   done = 至少签发过一枚，且本机已有一台设备核销过

一条贯穿全文件的纪律：**能自证的说"已验证"，不能自证的直说"要你自己确认"**。
第 2 步的"外部能不能访问到你"就是后者 —— 本机再怎么探测也只是从 127.0.0.1
打自己，穿不透反代与防火墙。假装验过，就是让人在装机现场才发现连不上。
"""

from . import config as cfgmod
from . import instance_urls as iu
from . import pairing
from . import paths
from . import proc
from . import secrets as sec
from . import health

STEP_KEYS = ("site", "address", "tokens", "service", "enroll")


def _site_ok(cfg: dict) -> tuple:
    site = cfg.get("site") or {}
    name = str(site.get("name") or "").strip()
    if not name:
        return False, "站点名称为空", "填一个能让你自己认出来的名字（例如：实验中学 · 集控）"
    return True, "站点名称：%s" % name, ""


def _address_ok(cfg: dict) -> tuple:
    net = cfg.get("network") or {}
    pub = str(net.get("publicBase") or "").strip()
    if not pub:
        return False, "对外地址未填", "填成 https://你的域名 或 http://你的IP:端口（装机包靠它生成）"
    norm = iu.normalize_base(pub)
    if not norm:
        return False, "对外地址形状不合法：%r" % pub, "只能填 协议://主机[:端口]，不要带路径、不要带结尾斜杠"
    if iu.is_vendor_base(norm):
        return False, "对外地址仍指向本项目官方域名（%s）" % norm,             "改成你自己的域名或 IP：指向官方域名等于把设备接到别人那套云端上"
    return True, "对外地址：%s" % norm, ""


def _tokens_ok(cfg: dict) -> tuple:
    toks = cfg.get("tokens") or {}
    weak = [k for k in ("deviceToken", "adminToken", "ticketSecret", "consoleToken")
            if sec.is_weak(str(toks.get(k) or ""))]
    if weak:
        return False, "过弱或缺失：" + "、".join(weak), "在「令牌」页点一次重新生成（会自动补齐）"
    return True, "四把令牌已就位", ""


def _service_ok(cfg: dict) -> tuple:
    st = proc.cloud_status()
    if not st.get("running"):
        return False, "云端没在运行", "点「启动云端」；起不来先看「体检」页的红项"
    probe = health.probe_cloud(cfg)
    bad = [c["name"] for c in probe.get("checks", []) if not c.get("ok")]
    if bad:
        return False, "云端在跑但探测未过：" + "、".join(bad), "看「总览 → 健康探测」的逐项 detail"
    return True, "云端运行中 pid=%s，四项探测全过" % st.get("pid"), ""


def _enroll_ok(cfg: dict) -> tuple:
    s = pairing.summary()
    if s["total"] == 0:
        return False, "还没签发过接入凭证", "在「接入设备」页签发一枚，装机时带过去"
    if s["devices"] == 0:
        return False, "已签发 %d 枚，但还没有任何设备核销过" % s["total"],             "把凭证连同装机信封拷到一台机器上跑一遍；核销后这里会变成已完成"
    return True, "%d 枚凭证 / %d 台设备已核销" % (s["total"], s["devices"]), ""


def status() -> dict:
    """整条初始化路径的当前状态。控制台首页与「初始化」页共用这一个真源。"""
    cfg = cfgmod.load()
    checks = {
        "site": _site_ok(cfg),
        "address": _address_ok(cfg),
        "tokens": _tokens_ok(cfg),
        "service": _service_ok(cfg),
        "enroll": _enroll_ok(cfg),
    }
    titles = {
        "site": "站点身份",
        "address": "对外地址",
        "tokens": "令牌",
        "service": "服务自证",
        "enroll": "接入凭证",
    }
    steps = []
    for k in STEP_KEYS:
        done, evidence, fix = checks[k]
        steps.append({
            "key": k,
            "title": titles[k],
            "done": bool(done),
            "evidence": evidence,
            "fix": fix if not done else "",
        })
    done_n = sum(1 for s in steps if s["done"])
    first_open = next((s["key"] for s in steps if not s["done"]), "")
    return {
        "ok": done_n == len(steps),
        "steps": steps,
        "done": done_n,
        "total": len(steps),
        "firstOpen": first_open,
        # 第 2 步那句"要你自己确认"是全文件最重要的诚实点，写进返回值而不是靠界面记
        "notes": [
            "第 2 步只校验地址形状与是否指向官方域名；「外网真的能访问到你」本机证不了，"
            "要你在浏览器里从外网打开一次才算。",
            "第 4 步看的是服务能不能回应，不是进程还在不在。",
            "第 5 步以「有没有设备真核销过」为准，不是以「发过几张纸」为准。",
        ],
    }


def apply_bootstrap(site_name: str = "", school_name: str = "",
                    public_base: str = "", bind_host: str = "",
                    bind_port: int = 0, console_port: int = 0) -> dict:
    """一次把首次填的东西落盘。只改传进来的项，不动其余配置。

    刻意不在这里"顺手帮你选个端口"：端口撞了是本机环境问题，
    猜一个数字只会把问题推到下一次重启。
    """
    cfg = cfgmod.load()
    changed = []
    if site_name:
        cfg.setdefault("site", {})["name"] = str(site_name).strip()[:60]
        changed.append("site.name")
    if school_name:
        cfg.setdefault("site", {})["schoolName"] = str(school_name).strip()[:60]
        changed.append("site.schoolName")
    if public_base:
        cfg.setdefault("network", {})["publicBase"] = iu.normalize_base(public_base)
        changed.append("network.publicBase")
    if bind_host:
        cfg.setdefault("network", {})["bindHost"] = str(bind_host).strip()
        changed.append("network.bindHost")
    if bind_port:
        cfg.setdefault("network", {})["bindPort"] = int(bind_port)
        changed.append("network.bindPort")
    if console_port:
        cfg.setdefault("console", {})["port"] = int(console_port)
        changed.append("console.port")
    if cfgmod.ensure_tokens(cfg):
        changed.append("tokens（自动补齐）")
    cfgmod.save(cfg)
    cfgmod.write_env_file(cfg)
    return {
        "ok": True,
        "changed": changed,
        "problems": [p for p in cfgmod.validate(cfg) if "publicBase 为空" not in p],
        "status": status(),
    }
