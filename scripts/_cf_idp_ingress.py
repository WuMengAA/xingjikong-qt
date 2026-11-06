# -*- coding: utf-8 -*-
"""CF ingress 只读盘点 / 幂等写入（oauth.* / login.* -> 本机 IDP 8861）。

纪律（用户铁律 + AGENTS.md §4）：
  * 生产动作走受管 Python，绝不用 cmd/PowerShell。
  * CF 凭据走 dsh-vault：脚本内部解密，明文不进对话、不落盘、不打印。
  * 默认只读干跑：verify token + 读现有 ingress + 读 DNS + 打印合并预览。
  * 仅 --apply 才 PUT ingress / 建 DNS；且必须先满足 IDP 常驻（否则公网 502）。
  * 新路由必须插在第一条通配规则之前（ingress 从上往下先命中先生效；
    通配 *.zone 会吞掉所有子域，这是脚本 add-cloud-ingress.ps1 里记过的血案）。

用法：
  <受管 python> scripts/_cf_idp_ingress.py            # 只读干跑
  <受管 python> scripts/_cf_idp_ingress.py --apply    # 真正推送（需 IDP 已常驻）
"""
import os
import sys
import json
import socket
import importlib.util
import urllib.request
import urllib.error

ROOT = r"D:\Stelarith\Stelarith-xingjikong-qt"
VAULT_SCRIPT = os.path.join(ROOT, "Stelarith-cloud", "scripts", "vault.py")
DSH_VAULT = r"C:\Users\Administrator\.dsh\vault"

ACCOUNT_ID = "ed7cc9ac1be3bea41051bb4e56ef1279"
TUNNEL_ID = "9d95ef14-54c4-4637-894b-0aa91ead6bf6"
ZONE = "245959623.xyz"
API = "https://api.cloudflare.com/client/v4"

NEW_HOSTS = ["oauth." + ZONE, "login." + ZONE]
ORIGIN = "http://127.0.0.1:8861"  # 2026-11-06：必须写 IPv4 —— IDP 只绑 127.0.0.1（config.js HOST），localhost 在 Windows 常解析成 ::1 会让公网 502（未常驻时不可 --apply）

def load_tokens():
    """从 dsh-vault 读全部凭据、自动筛 CF 候选（只在内存里，绝不打印明文）。

    不硬编码键名：用户重存凭据时键名会变（历史 CF-user / cf_lp / cf_mmfwmy，
    现 cf_api / cf_id）。read_vault 给出 {name: blob}，逐个解密后按两条判据筛：
      ① 名字带 cf（大小写不敏感）或值形态像 CF token（cfat_ 开头 / 32 位 hex
         的 Global API Key / 64 位 hex）；② github-pat 等噪声靠名字排除。
    这比维护一张会过时的候选清单稳；verify() 仍会逐个实测有效性。
    """
    import re
    spec = importlib.util.spec_from_file_location("vaultmod", VAULT_SCRIPT)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    mod.vault_dir = lambda: DSH_VAULT
    key = mod.load_master_key()
    entries = mod.read_vault(key)
    out = []
    for name, blob in entries.items():
        if not blob:
            continue
        low = name.lower()
        if "github" in low or "pat" in low:
            continue
        # 2026-11-07：idp_session_secret 是 64 位 hex，会被下面的「形态像 CF token」判据
        # 误当候选（实测确实误报）。密钥类名字一律排除，别让无关凭据进 CF 候选池。
        if any(w in low for w in ("secret", "session", "token", "key", "password")):
            continue
        try:
            val = mod.decrypt_value(key, blob).decode("utf-8").strip()
        except Exception:
            continue
        if not val:
            continue
        looks_cf = ("cf" in name.lower()
                    or val.startswith("cfat_")
                    or bool(re.fullmatch(r"[0-9a-fA-F]{32}", val))
                    or bool(re.fullmatch(r"[0-9a-fA-F]{64}", val)))
        if looks_cf:
            out.append((name, val))
    return out


def cf(token, method, path, body=None, timeout=30):
    url = API + path
    data = json.dumps(body).encode("utf-8") if body is not None else None
    req = urllib.request.Request(url, data=data, method=method)
    req.add_header("Authorization", "Bearer " + token)
    req.add_header("Content-Type", "application/json")
    req.add_header("Accept", "application/json")
    try:
        with urllib.request.urlopen(req, timeout=timeout) as r:
            return r.status, json.loads(r.read().decode("utf-8") or "{}")
    except urllib.error.HTTPError as e:
        try:
            return e.code, json.loads(e.read().decode("utf-8") or "{}")
        except Exception:
            return e.code, {}
    except Exception as e:
        return 0, {"error": str(e)}


def mask(t):
    return (t[:6] + "..." + t[-4:]) if len(t) > 14 else "<short>"


def verify(token):
    """对齐 add-cloud-ingress.ps1：user-owned 与 account-owned 两种 verify 都试。"""
    for p in ("/user/tokens/verify", "/accounts/%s/tokens/verify" % ACCOUNT_ID):
        st, j = cf(token, "GET", p)
        if st == 200 and (j.get("result") or {}).get("status") == "active":
            return True, p
    return False, ""


def show_rule(i, r):
    h = r.get("hostname")
    p = r.get("path")
    label = h or (("path=" + str(p)) if p else "<catch-all>")
    print("  %2d. %-34s %s" % (i, label, r.get("service")))


def main():
    apply = "--apply" in sys.argv
    tokens = load_tokens()
    print("vault 候选 CF 键：", [n for n, _ in tokens])
    if not tokens:
        print("FAIL: vault 无可用 CF 凭据")
        return 2

    chosen = None
    for name, tok in tokens:
        ok, via = verify(tok)
        print("  %-14s %-16s verify=%s%s" % (name, mask(tok), ok, (" via " + via) if ok else ""))
        if ok and chosen is None:
            chosen = (name, tok)
    if not chosen:
        print("FAIL: 无有效 CF API token（或权限不足 / 非 token 类型凭据）")
        return 2
    name, token = chosen
    print("选中：", name, mask(token))

    # ---- 读现有 ingress ----
    st, j = cf(token, "GET", "/accounts/%s/cfd_tunnel/%s/configurations" % (ACCOUNT_ID, TUNNEL_ID))
    ingress = []
    if st == 200:
        cfg = (j.get("result") or {}).get("config") or {}
        ingress = list(cfg.get("ingress") or [])
    else:
        print("WARN: 读 ingress 失败 HTTP", st, (j.get("errors") or j.get("error")))
    print("\n现有 ingress 规则 %d 条（顺序有意义）：" % len(ingress))
    for i, r in enumerate(ingress):
        show_rule(i, r)

    # ---- 合并预览 ----
    def is_wild(r):
        return "*" in (r.get("hostname") or "")

    cleaned = [r for r in ingress if (r.get("hostname") not in NEW_HOSTS)]
    catch = None
    body = []
    for r in cleaned:
        if not r.get("hostname") and not r.get("path"):
            catch = r
            continue
        body.append(r)
    first_wild = next((i for i, r in enumerate(body) if is_wild(r)), len(body))
    merged = (body[:first_wild]
              + [{"hostname": h, "service": ORIGIN} for h in NEW_HOSTS]
              + body[first_wild:])
    merged.append(catch or {"service": "http_status:404"})

    print("\n合并后 ingress（干跑预览，未推送）：")
    for i, r in enumerate(merged):
        show_rule(i, r)

    # ---- DNS 现状 ----
    st, j = cf(token, "GET", "/zones?name=" + ZONE)
    zone_id = (j.get("result") or [{}])[0].get("id") if st == 200 else None
    print("\nZone %s -> %s" % (ZONE, zone_id or "读不到（缺 Zone:Read）"))
    dns_missing = []
    if zone_id:
        for h in NEW_HOSTS:
            st2, j2 = cf(token, "GET", "/zones/%s/dns_records?name=%s" % (zone_id, h))
            recs = (j2.get("result") or []) if st2 == 200 else []
            if recs:
                print("  DNS %-28s 已存在 -> %s proxied=%s" % (h, recs[0].get("content"), recs[0].get("proxied")))
            else:
                print("  DNS %-28s 缺失，--apply 时建 CNAME" % h)
                dns_missing.append(h)

    # ---- 客观前置：IDP 是否常驻 ----
    s = socket.socket()
    s.settimeout(1)
    up = s.connect_ex(("127.0.0.1", 8861)) == 0
    s.close()
    print("\nIDP 回源 127.0.0.1:8861 是否监听：", up)
    if not up:
        print("[!] 现在 --apply 会让公网拿到 502（回源无服务）；本脚本会拒绝推送。", file=sys.stderr)

    if not apply:
        print("\n[干跑] 未推送任何配置。确认无误且 IDP 常驻后加 --apply。")
        return 0

    if not up:
        print("FAIL: IDP 未常驻，拒绝推送 ingress（避免公网 502）。", file=sys.stderr)
        return 3

    # ---- 写操作（唯一会改变生产配置的地方）----
    put = {"config": {"ingress": merged, "warp-routing": {"enabled": False}}}
    st, j = cf(token, "PUT", "/accounts/%s/cfd_tunnel/%s/configurations" % (ACCOUNT_ID, TUNNEL_ID), put)
    print("\nPUT ingress -> HTTP", st, "success=", j.get("success"))
    if st != 200 or not j.get("success"):
        print("FAIL: ingress 推送失败", j.get("errors"), file=sys.stderr)
        return 4

    if zone_id:
        target = TUNNEL_ID + ".cfargotunnel.com"
        for h in NEW_HOSTS:
            st2, j2 = cf(token, "GET", "/zones/%s/dns_records?name=%s" % (zone_id, h))
            if st2 == 200 and (j2.get("result") or []):
                print("  DNS %s 已存在，跳过" % h)
                continue
            st3, j3 = cf(token, "POST", "/zones/%s/dns_records" % zone_id,
                         {"type": "CNAME", "name": h, "content": target, "proxied": True})
            print("  DNS %s 创建 -> HTTP %s success=%s" % (h, st3, j3.get("success")))

    print("\n完成：连接器约 30s 内生效（无需重启 cloudflared）。")
    return 0


if __name__ == "__main__":
    sys.exit(main())
