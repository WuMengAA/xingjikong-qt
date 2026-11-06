# -*- coding: utf-8 -*-
"""CF 凭据形态诊断 + 认证组合只读测试（绝不打印明文、绝不写配置）。

背景：用户重存了 CF 凭据，vault 里现在只剩两个 cf_ 前缀的键（键名会变，
旧脚本硬编码 cf_lp / cf_mmfwmy / CF-user 已失效）。本版改为自动发现所有
cf_ 键，并对「Bearer API Token」与「Global API Key 两件套」两类认证方式
穷举组合，各发只读请求判定哪套真能读隧道/Zone。

纪律：
  * 明文只在进程内存，绝不打印值本身，只打印形态（长度/前缀/类别）。
  * 全程只读：GET verify / tunnel list / tunnel configurations / zones。
  * 不 PUT、不建 DNS、不改任何生产配置。

用法：
  <受管 python> scripts/_cf_probe_auth.py
"""
import os
import re
import json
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

# 三个只读探测端点：任一 200+success 即证明这套认证可读
PATHS = [
    ("tunnel-config", "/accounts/%s/cfd_tunnel/%s/configurations" % (ACCOUNT_ID, TUNNEL_ID)),
    ("tunnel-list", "/accounts/%s/cfd_tunnel?is_deleted=false" % ACCOUNT_ID),
    ("zone", "/zones?name=%s" % ZONE),
]


def load_all():
    spec = importlib.util.spec_from_file_location("vaultmod", VAULT_SCRIPT)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    mod.vault_dir = lambda: DSH_VAULT
    key = mod.load_master_key()
    entries = mod.read_vault(key)
    out = {}
    for n, blob in entries.items():
        try:
            out[n] = mod.decrypt_value(key, blob).decode("utf-8").strip()
        except Exception:
            out[n] = None
    return out


def shape(v):
    """只描述形态，绝不回显值。"""
    if v is None:
        return "<解密失败>"
    n = len(v)
    flags = []
    if v.startswith("cfat_"):
        flags.append("cfat_API_Token")
    if re.fullmatch(r"[0-9a-fA-F]{32,}", v):
        flags.append("hex%d" % n)
    if "@" in v and "." in v.split("@")[-1]:
        flags.append("email")
    if v.startswith("ed7cc9") or v == ACCOUNT_ID:
        flags.append("AccountId")
    if re.fullmatch(r"[A-Za-z0-9_\-]{40}", v):
        flags.append("token40")
    if not flags:
        flags.append("opaque")
    return "len=%d [%s]" % (n, ",".join(flags))


def category(v):
    """给组合生成用的粗分类（不打印值）。"""
    if v is None:
        return "bad"
    if "@" in v and "." in v.split("@")[-1]:
        return "email"
    if re.fullmatch(r"[0-9a-fA-F]{64}", v):
        return "key64"          # 极可能是 Global API Key
    if re.fullmatch(r"[0-9a-fA-F]{32}", v):
        return "id32"           # 极可能是 Account ID
    if v.startswith("cfat_") or re.fullmatch(r"[A-Za-z0-9_\-]{40}", v):
        return "token"          # 极可能是 API Token
    return "opaque"


def req(headers, path, timeout=25):
    r = urllib.request.Request(API + path)
    for k, val in headers.items():
        r.add_header(k, val)
    r.add_header("Accept", "application/json")
    try:
        with urllib.request.urlopen(r, timeout=timeout) as resp:
            return resp.status, json.loads(resp.read().decode("utf-8") or "{}")
    except urllib.error.HTTPError as e:
        try:
            return e.code, json.loads(e.read().decode("utf-8") or "{}")
        except Exception:
            return e.code, {}
    except Exception as e:
        return 0, {"error": str(e)}


def brief(j):
    errs = j.get("errors") or ([] if j.get("success") else [j.get("error")])
    e = errs[0] if errs else None
    if isinstance(e, dict):
        e = "%s/%s" % (e.get("code"), e.get("message"))
    return "success=%s err=%s" % (j.get("success"), e)


def main():
    vals = load_all()
    cf_keys = sorted([n for n in vals if n.lower().startswith("cf_")])
    print("== vault 中 cf_ 凭据形态（不打印值）==")
    if not cf_keys:
        print("  (无 cf_ 前缀凭据)")
    for n in cf_keys:
        print("  %-14s %-28s category=%s" % (n, shape(vals.get(n)), category(vals.get(n))))

    combos = []
    # 1) 每个 cf_ 值都当 Bearer API Token 试（无害多试）
    for n in cf_keys:
        v = vals.get(n)
        if v:
            combos.append(("Bearer %s" % n, {"Authorization": "Bearer " + v}))
    # 2) Global API Key 两件套：所有有序对 (email候选, key候选) 都试
    #    email 候选放宽到「看起来像 email 或不是纯 hex/id 的值」，
    #    key 候选放宽到「64hex 或任意非 email 值」——不臆断哪个是哪个。
    for en in cf_keys:
        ev = vals.get(en)
        if not ev:
            continue
        for kn in cf_keys:
            kv = vals.get(kn)
            if not kv or kn == en:
                continue
            combos.append(("GlobalAPIKey %s+%s" % (en, kn),
                           {"X-Auth-Email": ev, "X-Auth-Key": kv}))

    print("\n== 认证组合 × 只读端点矩阵 ==")
    winners = []
    for label, hdr in combos:
        cells = []
        for pname, path in PATHS:
            st, j = req(hdr, path)
            ok = (st == 200 and j.get("success"))
            cells.append("%s:%s%s" % (pname, st, "*" if ok else ""))
            if ok and pname == "tunnel-config":
                winners.append((label, pname, hdr))
        print("  %-38s %s" % (label, "  ".join(cells)))

    print("\n能读 tunnel-config 的组合：", [w[0] for w in winners] or "无")
    # 退一步：能读 zone 也算「凭据有效但 Tunnel 权限不足」
    zone_ok = []
    for label, hdr in combos:
        st, j = req(hdr, "/zones?name=%s" % ZONE)
        if st == 200 and j.get("success"):
            zone_ok.append(label)
    print("能读 Zone 的组合：", zone_ok or "无")

    choice = os.path.join(ROOT, "scripts", "_cf_auth_choice.txt")
    if winners:
        label, _, _ = winners[0]
        with open(choice, "w", encoding="utf-8") as f:
            f.write(label)
        print("\n胜出组合已记入 scripts/_cf_auth_choice.txt（只记组合名，不含明文）：", label)
        # 顺带列现有 ingress，确认读权限也够看规则
        st, j = req(winners[0][2], PATHS[0][1])
        rules = ((j.get("result") or {}).get("config") or {}).get("ingress") or []
        print("现有 ingress 规则：%d 条" % len(rules))
        for i, r in enumerate(rules):
            print("  %2d. %-34s %s" % (i, r.get("hostname") or ("path=" + str(r.get("path")) if r.get("path") else "<catch-all>"), r.get("service")))
    else:
        print("\n结论：现有 cf_ 凭据没有能读隧道配置的组合。")
        # 补充定性：token 可能能「列隧道」，却读不了「硬编码 TUNNEL_ID 的 configurations」。
        # 两种可能：① Account>Cloudflare Tunnel 权限不足；② 硬编码 TUNNEL_ID 早已失效。
        # 用能列隧道的 Bearer 组合取回真实 tunnel id，逐个试 configurations —— 纯只读，
        # 打印的只是资源标识（id/name），不是凭据。
        for label, hdr in combos:
            if not label.startswith("Bearer "):
                continue
            st, j = req(hdr, "/accounts/%s/cfd_tunnel?is_deleted=false" % ACCOUNT_ID)
            if st != 200 or not j.get("success"):
                continue
            tunnels = j.get("result") or []
            print("\n[%s] 列出 %d 条隧道；脚本硬编码 TUNNEL_ID=%s" % (label, len(tunnels), TUNNEL_ID))
            for t in tunnels:
                print("  - id=%s name=%s" % (t.get("id"), t.get("name")))
            for t in tunnels:
                tid = t.get("id")
                if not tid:
                    continue
                st2, j2 = req(hdr, "/accounts/%s/cfd_tunnel/%s/configurations" % (ACCOUNT_ID, tid))
                ok2 = st2 == 200 and j2.get("success")
                print("  configurations(%s): HTTP %s %s" % (tid, st2, "可读*" if ok2 else brief(j2)))
                if ok2:
                    rules = ((j2.get("result") or {}).get("config") or {}).get("ingress") or []
                    print("    ingress 规则 %d 条" % len(rules))
                    for i, r in enumerate(rules):
                        print("      %2d. %-34s %s" % (
                            i,
                            r.get("hostname") or ("path=" + str(r.get("path")) if r.get("path") else "<catch-all>"),
                            r.get("service")))
            # 经典 cfd_tunnel 列表为空 ⇒ 可能是 remotely-managed（v2）隧道，或 token 属于别的账户。
            # 补一组纯只读探测：token 自身 / 可访问账户 / v2 tunnels / zone 归属。
            print("\n-- 深探（只读，判定账户归属与隧道代次）--")
            for pname, path in [
                ("user", "/user"),
                ("accounts", "/accounts"),
                ("v2-tunnels", "/accounts/%s/tunnels?is_deleted=false" % ACCOUNT_ID),
            ]:
                st3, j3 = req(hdr, path)
                res = j3.get("result")
                if pname == "user" and isinstance(res, dict):
                    print("  %-14s HTTP %s email=%s" % (pname, st3, res.get("email")))
                elif pname == "accounts" and isinstance(res, list):
                    print("  %-14s HTTP %s accounts=%s" % (
                        pname, st3, [(a.get("id"), a.get("name")) for a in res[:6]]))
                elif pname == "v2-tunnels" and isinstance(res, list):
                    print("  %-14s HTTP %s count=%d" % (pname, st3, len(res)))
                    for t in res[:8]:
                        print("     - id=%s name=%s" % (t.get("id"), t.get("name")))
                    for t in res[:8]:
                        tid = t.get("id")
                        if tid:
                            st4, j4 = req(hdr, "/accounts/%s/tunnels/%s/configurations" % (ACCOUNT_ID, tid))
                            print("       configurations(%s): HTTP %s %s" % (
                                tid, st4, "可读*" if (st4 == 200 and j4.get("success")) else brief(j4)))
                else:
                    print("  %-14s HTTP %s %s" % (pname, st3, brief(j3)))
            break
        print("\n  * 若某个 Bearer 能读 Zone 却读不了 tunnel-config ⇒ token 缺 Account>Cloudflare Tunnel>Read 权限；")
        print("  * 若全部 401 ⇒ token 无效或权限全缺；")
        print("  * Global API Key 必须是「账号邮箱 + Global API Key」两件套，且邮箱不能是 32 位 hex 的 Account ID。")
        if os.path.exists(choice):
            os.remove(choice)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
