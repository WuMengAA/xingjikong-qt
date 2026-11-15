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


def cmd_setup(args) -> int:
    """打印初始化路径。与「初始化」页同一个真源 —— 哪个先做都一致。"""
    from . import setup as setupmod
    st = setupmod.status()
    print("初始化：完成 %d / %d" % (st["done"], st["total"]))
    for s in st["steps"]:
        mark = "[完成]" if s["done"] else "[待办]"
        print("  %s %s  %s" % (mark, s["title"], s["evidence"]))
        if not s["done"] and s["fix"]:
            print("        怎么过：%s" % s["fix"])
    print("")
    for n in st["notes"]:
        print("· " + n)
    return 0 if st["ok"] else 1


def cmd_enroll(args) -> int:
    """签发 / 列出 / 作废 / 核销接入凭证（不打开控制台也能干这些）。"""
    from . import pairing as pmod
    from . import config as cfgmod
    op = getattr(args, "op", "") or "list"
    if op == "issue":
        item = pmod.issue(args.label or "未命名", args.kind or pmod.KIND_DEVICE,
                          args.uses, args.ttl, args.note or "")
        print("已签发：%s  （%s，可用 %s）" % (
            item["code"], item["label"],
            "不限次" if item["maxUses"] <= 0 else "%d 次" % item["maxUses"]))
        if item["expiresAt"]:
            print("有效期至：%s" % item["expiresAt"])
        cfg = cfgmod.load()
        base = str((cfg.get("network") or {}).get("publicBase") or "")
        if not base:
            print("⚠ 对外地址还没配：装机包下载会被拒绝（先 init --public-base 或在控制台填）")
        return 0
    if op == "revoke":
        r = pmod.revoke(args.id or "", args.reason or "cli")
        print(r["message"])
        return 0 if r["ok"] else 1
    if op == "consume":
        r = pmod.consume(args.code or "", args.uid or "", args.note or "")
        print(r["reason"])
        return 0 if r["ok"] else 1
    items = pmod.listing()
    if not items:
        print("还没有签发过任何凭证。签发：supercloud enroll issue --label \"高一(3)班\"")
        return 0
    print("%-8s %-16s %-18s %-6s %-6s" % ("状态", "凭证码", "标签", "用", "有效期"))
    for it in items:
        used = "%d/%s" % (it["used"], "不限" if not it["maxUses"] else it["maxUses"])
        print("%-8s %-16s %-18s %-6s %-6s" % (
            it["status"], it["code"], it["label"], used,
            it["expiresAt"] or "不过期"))
    s = pmod.summary()
    print("")
    print("共 %d 张：可用 %d / 用完 %d / 过期 %d / 作废 %d；已核销设备 %d 台" % (
        s["total"], s["active"], s["usedup"], s["expired"], s["revoked"], s["devices"]))
    return 0


def cmd_setup_apply(args) -> int:
    """桌面控制台「保存首次配置」走这里。输出 JSON 供 C++ 解析。"""
    from . import setup as setupmod
    r = setupmod.apply_bootstrap(
        site_name=args.site, school_name=args.school,
        public_base=args.base, bind_host=args.bind_host,
        bind_port=args.bind_port, console_port=args.console_port,
    )
    print(json.dumps({"ok": True, "changed": r["changed"],
                      "problems": r["problems"], "done": r["status"]["done"]},
                     ensure_ascii=False))
    return 0


def cmd_enroll_issue(args) -> int:
    """桌面控制台「签发」走这里。把明文 code 回给界面显示一次。"""
    from . import pairing as pmod
    it = pmod.issue(args.label, args.kind, args.uses, args.ttl)
    print(json.dumps({"ok": True, "code": it["code"], "id": it["id"],
                      "label": it["label"], "expiresAt": it["expiresAt"]},
                     ensure_ascii=False))
    return 0


def cmd_enroll_revoke(args) -> int:
    from . import pairing as pmod
    r = pmod.revoke(args.id, args.reason)
    print(json.dumps(r, ensure_ascii=False))
    return 0 if r["ok"] else 1


def cmd_config_apply(args) -> int:
    """桌面控制台「保存配置」走这里。

    ★ patch 从 **stdin** 读，不从命令行参数拼：配置里有反斜杠路径、
      引号、中文，任何一层 shell 转义都会把它们吃掉
      （这条在本项目已经踩过两次）。C++ 侧用 QProcess::write 直接写 stdin。
    """
    raw = sys.stdin.read()
    try:
        patch = json.loads(raw)
    except Exception as e:
        print(json.dumps({"ok": False, "message": "配置 JSON 解析失败：%s" % e}, ensure_ascii=False))
        return 1
    if not isinstance(patch, dict):
        print(json.dumps({"ok": False, "message": "配置必须是对象"}, ensure_ascii=False))
        return 1

    cur = cfgmod.load()
    # 与网页控制台的 /api/super/config 用同一个合并函数（不复制一遍逻辑）
    from .api import _merge_sections
    merged = _merge_sections(cur, patch)
    problems = cfgmod.validate(merged)
    cfgmod.save(merged)
    cfgmod.write_env_file(merged)
    print(json.dumps({"ok": True, "message": "已保存配置；改端口/地址后需重启云端才生效",
                      "problems": problems}, ensure_ascii=False))
    return 0


def cmd_tokens_regen(args) -> int:
    """桌面控制台「重新生成四把令牌」走这里。输出 JSON（不含明文）。"""
    cur = cfgmod.load()
    cur.setdefault("tokens", {}).update(sec.generate_set())
    cfgmod.save(cur)
    cfgmod.write_env_file(cur)
    print(json.dumps({"ok": True,
                      "message": "四把令牌已重新生成；设备令牌变了，所有教室机需重新下发"},
                     ensure_ascii=False))
    return 0


def cmd_snapshot(args) -> int:
    """一次性输出全部状态（JSON）。桌面控制台与排障共用这一个真源。"""
    from . import snapshot as snapmod
    print(json.dumps(snapmod.build(args.lines), ensure_ascii=False))
    return 0


def cmd_act(args) -> int:
    """动作入口：桌面控制台点按钮时调这一条。

    为什么动作也走 CLI 而不是让 Qt 直接调 Python 函数：
    桌面端是独立进程，跨进程只能靠命令行或 HTTP。走命令行的话，
    Qt 只需要知道「supercloud.py act start」这一条契约，
    不必把 Python 的对象模型也搬进 C++。
    """
    op = args.op
    if op == "start":
        r = procmod.start_cloud(cfgmod.load())
    elif op == "stop":
        r = procmod.stop_cloud()
    elif op == "restart":
        procmod.stop_cloud()
        time.sleep(0.6)
        r = procmod.start_cloud(cfgmod.load())
    elif op == "backup":
        r = backupmod.run(cfgmod.load(), force_plain=args.plain)
    else:
        print(json.dumps({"ok": False, "message": "未知动作 %s" % op}, ensure_ascii=False))
        return 2
    print(json.dumps(r, ensure_ascii=False))
    return 0 if r.get("ok") else 1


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

    p = sub.add_parser("setup-apply", help="桌面控制台专用：保存首次配置（JSON 输出）")
    p.add_argument("--site", default="")
    p.add_argument("--school", default="")
    p.add_argument("--base", default="")
    p.add_argument("--bind-host", default="")
    p.add_argument("--bind-port", type=int, default=0)
    p.add_argument("--console-port", type=int, default=0)
    p.set_defaults(func=cmd_setup_apply)

    p = sub.add_parser("enroll-issue", help="桌面控制台专用：签发凭证（JSON 输出）")
    p.add_argument("--label", default="未命名")
    p.add_argument("--kind", default="device", choices=["device", "batch"])
    p.add_argument("--uses", type=int, default=1)
    p.add_argument("--ttl", type=int, default=72)
    p.set_defaults(func=cmd_enroll_issue)

    p = sub.add_parser("enroll-revoke", help="桌面控制台专用：作废凭证（JSON 输出）")
    p.add_argument("--id", required=True)
    p.add_argument("--reason", default="桌面控制台")
    p.set_defaults(func=cmd_enroll_revoke)

    p = sub.add_parser("config-apply", help="桌面控制台专用：从 stdin 读配置补丁（JSON 输出）")
    p.add_argument("--stdin", action="store_true")
    p.set_defaults(func=cmd_config_apply)

    p = sub.add_parser("tokens-regen", help="桌面控制台专用：重新生成四把令牌（JSON 输出）")
    p.set_defaults(func=cmd_tokens_regen)

    p = sub.add_parser("snapshot", help="一次性输出全部状态（JSON），桌面控制台用")
    p.add_argument("--lines", type=int, default=200, help="日志尾部行数")
    p.set_defaults(func=cmd_snapshot)

    p = sub.add_parser("act", help="动作：start / stop / restart / backup")
    p.add_argument("op", choices=["start", "stop", "restart", "backup"])
    p.add_argument("--plain", action="store_true", help="备份不加密（仅 backup）")
    p.set_defaults(func=cmd_act)

    p = sub.add_parser("setup", help="初始化路径：五步各自完成没、还差什么")
    p.set_defaults(func=cmd_setup)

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
    p = sub.add_parser("enroll", help="接入凭证：签发 / 列出 / 作废 / 核销")
    p.add_argument("op", nargs="?", default="list",
                   choices=["list", "issue", "revoke", "consume"], help="默认 list")
    p.add_argument("--label", default="", help="写给自己看的标签")
    p.add_argument("--kind", default="device", choices=["device", "batch"])
    p.add_argument("--uses", type=int, default=1, help="可用次数，0=不限")
    p.add_argument("--ttl", type=int, default=72, help="有效期小时，0=不过期")
    p.add_argument("--note", default="")
    p.add_argument("--code", default="")
    p.add_argument("--uid", default="")
    p.add_argument("--id", default="")
    p.add_argument("--reason", default="")
    p.set_defaults(func=cmd_enroll)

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

