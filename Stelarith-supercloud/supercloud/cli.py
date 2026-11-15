"""命令行入口：supercloud <命令>。

为什么同时要 CLI 和界面：
· 首次部署、机器上还没配好时，只能敲命令（界面还起不来）。
· 排障时 CLI 的输出可以贴进工单，界面的东西贴不出来。
两者的判断逻辑完全共用，CLI 不重复实现一遍。
"""

import argparse
import json
import sys
import time

from . import paths
from . import config as cfgmod
from . import proc as procmod
from . import health as healthmod
from . import doctor as doctormod
from . import backup as backupmod
from . import secrets as sec


def _cfg() -> dict:
    paths.ensure_dirs()
    cfg = cfgmod.load()
    if cfgmod.ensure_tokens(cfg):
        cfgmod.save(cfg)
        cfgmod.write_env_file(cfg)
    return cfgmod.load()


def _print_obj(title: str, obj) -> None:
    print("== %s ==" % title)
    print(json.dumps(obj, ensure_ascii=False, indent=2))


def cmd_init(args) -> int:
    """首次初始化：建目录、生成配置、填令牌、写 cloud.env。幂等。"""
    paths.ensure_dirs()
    existed = paths.CONFIG_FILE.exists()
    cfg = cfgmod.load()
    changed = cfgmod.ensure_tokens(cfg)
    if args.public_base:
        cfg.setdefault("network", {})["publicBase"] = args.public_base.rstrip("/")
        changed = True
    if args.port:
        cfg.setdefault("network", {})["bindPort"] = int(args.port)
        changed = True
    if args.console_port:
        cfg.setdefault("console", {})["port"] = int(args.console_port)
        changed = True
    if changed or not existed:
        cfgmod.save(cfg)
    cfgmod.write_env_file(cfg)
    cfg = cfgmod.load()
    print("初始化完成：%s" % paths.ROOT)
    print("  配置   %s%s" % (paths.CONFIG_FILE, "（新建）" if not existed else "（已存在，只补空项）"))
    print("  环境   %s" % paths.ENV_FILE)
    print("  数据   %s" % paths.DATA_DIR)
    print("")
    print("下一步：supercloud serve --open")
    if not cfg.get("network", {}).get("publicBase"):
        print("提醒：network.publicBase 还没填，装机包会拒绝生成。")
    return 0


def cmd_doctor(args) -> int:
    cfg = _cfg()
    r = doctormod.run(cfg)
    print("== 体检：%s ==" % r["root"])
    icon = {"error": "✗", "warn": "!", "info": "✓"}
    for c in r["checks"]:
        print("  %s %s：%s" % (icon.get(c["level"], "?"), c["name"], c["detail"]))
        if c["fix"] and c["level"] != "info":
            print("      修法：%s" % c["fix"])
    print("")
    print("结论：%s（错误 %d / 警告 %d）" % ("可用" if r["ok"] else "有问题", r["errors"], r["warnings"]))
    return 0 if r["ok"] else 1


def cmd_serve(args) -> int:
    from .api import ConsoleServer
    cfg = _cfg()
    paths.ensure_dirs()
    if cfg.get("console", {}).get("enabled", True) is False:
        print("console.enabled=false，按配置不启动控制台")
        return 2
    srv = ConsoleServer(cfg)
    try:
        url = srv.start()
    except OSError as e:
        print("控制台端口 %d 起不来：%s" % (srv.port, e))
        print("改 config/supercloud.json 的 console.port，或先停掉占用它的进程")
        return 1
    print("星集控 · 超级云端控制台")
    print("  地址   %s" % url)
    print("  令牌   %s" % (cfg.get("tokens", {}).get("consoleToken") or ""))
    print("  （令牌也保存在 config/supercloud.json 的 tokens.consoleToken）")
    print("")
    print("按 Ctrl+C 停止控制台（不会停云端服务）")
    if args.open:
        import webbrowser
        try:
            webbrowser.open(url)
        except Exception:
            pass
    try:
        while True:
            time.sleep(1)
    except KeyboardInterrupt:
        print("\n正在停止控制台…")
        srv.stop()
    return 0


def cmd_start(args) -> int:
    r = procmod.start_cloud(_cfg())
    print(r["message"])
    return 0 if r["ok"] else 1


def cmd_stop(args) -> int:
    r = procmod.stop_cloud(_cfg())
    print(r["message"])
    return 0 if r["ok"] else 1


def cmd_restart(args) -> int:
    r = procmod.restart_cloud(_cfg())
    print(r["message"])
    return 0 if r["ok"] else 1


def cmd_status(args) -> int:
    cfg = _cfg()
    st = procmod.cloud_status()
    _print_obj("运行状态", st)
    if st["running"]:
        _print_obj("健康探测", healthmod.probe_cloud(cfg))
    return 0


def cmd_probe(args) -> int:
    r = healthmod.probe_cloud(_cfg())
    print("== 健康探测 ==")
    for c in r["checks"]:
        print("  %s %s：%s" % ("✓" if c["ok"] else "✗", c["name"], c["detail"]))
    print("结果：%s（%d ms）" % ("正常" if r["ok"] else "异常", r["elapsedMs"]))
    return 0 if r["ok"] else 1


def cmd_backup(args) -> int:
    r = backupmod.run(_cfg(), force_plain=args.plain)
    print(r["message"])
    if r["vault"]:
        print("  产物 %s" % r["vault"])
    if r["remote"]:
        print("  副本 %s" % r["remote"])
    return 0 if r["ok"] else 1


def cmd_tokens(args) -> int:
    cfg = _cfg()
    if args.regenerate:
        cfg.setdefault("tokens", {}).update(sec.generate_set())
        cfgmod.save(cfg)
        cfgmod.write_env_file(cfg)
        print("已重新生成四把令牌：")
    else:
        print("当前令牌：")
    for k in ("deviceToken", "adminToken", "ticketSecret", "consoleToken"):
        label = {
            "deviceToken": "设备令牌（教室机 STE_QT_WS_TOKEN）",
            "adminToken": "管理端令牌（桌面端 / 控制台手敲）",
            "ticketSecret": "票据密钥（站点与云端共用；也用作备份加密口令）",
            "consoleToken": "控制台登录令牌",
        }[k]
        print("  %-28s %s" % (k, cfg["tokens"].get(k, "")))
        print("  %-28s %s" % ("", label))
    if args.regenerate:
        print("")
        print("注意：设备令牌变了 ⇒ 所有教室机要重新下发 agent.env 或重新装机。")
    return 0


def cmd_env(args) -> int:
    cfg = _cfg()
    p = cfgmod.write_env_file(cfg)
    print("已写出 %s" % p)
    print("（只用来看/排查；正常启动由控制台自动注入，不需要读这个文件）")
    return 0


def build_parser() -> argparse.ArgumentParser:
    ap = argparse.ArgumentParser(
        prog="supercloud",
        description="星集控 · 超级云端一体化运行包",
        epilog="先用 init 初始化，再用 doctor 体检，最后 serve 打开控制台。",
    )
    sub = ap.add_subparsers(dest="cmd")

    p = sub.add_parser("init", help="首次初始化（建目录、生成配置与令牌）")
    p.add_argument("--public-base", default="", help="本实例对外地址，如 https://cloud.school-a.edu.cn")
    p.add_argument("--port", type=int, default=0, help="云端主端口，默认 8788")
    p.add_argument("--console-port", type=int, default=0, help="控制台端口，默认 8798")
    p.set_defaults(func=cmd_init)

    p = sub.add_parser("doctor", help="体检：缺什么、冲突在哪、每项怎么修")
    p.set_defaults(func=cmd_doctor)

    p = sub.add_parser("serve", help="启动控制台（浏览器管理）")
    p.add_argument("--open", action="store_true", help="启动后自动打开浏览器")
    p.set_defaults(func=cmd_serve)

    p = sub.add_parser("start", help="启动云端服务")
    p.set_defaults(func=cmd_start)
    p = sub.add_parser("stop", help="停止云端服务")
    p.set_defaults(func=cmd_stop)
    p = sub.add_parser("restart", help="重启云端服务")
    p.set_defaults(func=cmd_restart)
    p = sub.add_parser("status", help="看运行状态")
    p.set_defaults(func=cmd_status)
    p = sub.add_parser("probe", help="健康探测（端口 / 公开端点 / 鉴权门 / 令牌）")
    p.set_defaults(func=cmd_probe)
    p = sub.add_parser("backup", help="立即备份一次")
    p.add_argument("--plain", action="store_true", help="不加密，只打 zip")
    p.set_defaults(func=cmd_backup)
    p = sub.add_parser("tokens", help="查看或重新生成令牌")
    p.add_argument("--regenerate", action="store_true", help="重新生成（会打乱现有部署）")
    p.set_defaults(func=cmd_tokens)
    p = sub.add_parser("env", help="把配置翻译成 cloud.env（只看，不影响启动）")
    p.set_defaults(func=cmd_env)
    return ap


def main(argv=None) -> int:
    ap = build_parser()
    args = ap.parse_args(argv)
    if not getattr(args, "func", None):
        ap.print_help()
        return 2
    return args.func(args)

