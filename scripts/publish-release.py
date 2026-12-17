"""按仓库 VERSION 发一次 GitHub Release 并上传安装包。

唯一分发通道 = GitHub Release（用户 2026-12-15 点单：不许再用本机/内网地址）。
用法：
    python -X utf8 scripts/publish-release.py                # 用 VERSION、上传 dist 里同版本 exe
    python -X utf8 scripts/publish-release.py --dry-run
"""
import importlib.util
import json
import mimetypes
import os
import sys
import urllib.request
import urllib.error

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OWNER_REPO = "WuMengAA/xingjikong-qt"
API = "https://api.github.com/repos/" + OWNER_REPO
VAULT_SCRIPT = os.path.join(ROOT, "Stelarith-cloud", "scripts", "vault.py")
PROXY = "https://gh.245959623.xyz/" + OWNER_REPO + "/releases/download/"


def version():
    with open(os.path.join(ROOT, "VERSION"), encoding="utf-8") as f:
        return f.read().strip()


def pat():
    spec = importlib.util.spec_from_file_location("vaultmod", VAULT_SCRIPT)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    mod.vault_dir = lambda: r"C:\Users\Administrator\.dsh\vault"
    # entries 存的是密文 base64，必须用 master.key 解一道（2026-12-15 修正：
    # 早先直接把密文当 PAT 发请求，得到 401）
    entries = mod.read_vault(mod.load_master_key())
    # 2026-12-15：旧键 github-pat 已失效（401），新 PAT 由用户经本地密钥库页写入 GitHub-270315
    blob = entries.get("GitHub-270315") or entries.get("github-pat") or entries.get("github_pat")
    if not blob:
        raise SystemExit("vault 里没有 GitHub PAT（GitHub-270315 / github-pat）")
    return mod.decrypt_value(mod.load_master_key(), blob).decode("utf-8").strip()


def req(url, method="GET", data=None, headers=None, raw=None):
    h = {"Authorization": "Bearer " + pat(), "Accept": "application/vnd.github+json",
         "User-Agent": "stelarith-release"}
    if headers:
        h.update(headers)
    body = raw if raw is not None else (json.dumps(data).encode() if data is not None else None)
    r = urllib.request.Request(url, data=body, method=method, headers=h)
    try:
        with urllib.request.urlopen(r, timeout=300) as resp:
            txt = resp.read()
            return resp.status, (json.loads(txt) if txt[:1] in (b"{", b"[") else txt)
    except urllib.error.HTTPError as e:
        return e.code, e.read().decode("utf-8", "replace")


def main():
    dry = "--dry-run" in sys.argv
    ver = version()
    tag = "v" + ver
    exe = os.path.join(ROOT, "Stelarith-control-qt", "dist", "stelarith-agent-setup-%s.exe" % ver)
    if not os.path.exists(exe):
        raise SystemExit("没有安装包：" + exe)
    fname = os.path.basename(exe)
    channel = "release"
    if "--channel" in sys.argv:
        idx = sys.argv.index("--channel")
        channel = sys.argv[idx + 1].strip().lower() if idx + 1 < len(sys.argv) else ""
    if channel not in ("release", "dev"):
        raise SystemExit("渠道只支持 release 与 dev（beta/alpha/stable 已停用）")
    if ver.endswith("-dev"):
        want = "dev"
    elif ver.endswith("-release"):
        want = "release"
    else:
        raise SystemExit("版本号必须带 -dev 或 -release 后缀：" + ver)
    if channel != want:
        raise SystemExit("版本后缀与渠道不符：%s 只能发 --channel %s" % (ver, want))
    pre = (channel == "dev")
    print("版本 %s / tag %s / 渠道=%s / prerelease=%s / 文件 %.1f MB"
          % (ver, tag, channel, pre, os.path.getsize(exe) / 1048576))
    if dry:
        return

    notes_path = os.path.join(ROOT, "docs", "releases", ver + ".md")
    notes_body = ""
    if os.path.exists(notes_path):
        with open(notes_path, "r", encoding="utf-8") as f:
            notes_body = f.read()
    else:
        print("⚠ 缺 docs/releases/%s.md 发版文案，Release 正文只能先放占位（小版本也必须写）" % ver)
    release_body = notes_body or ("自动发布：由 scripts/publish-release.py 从 VERSION=%s 生成。" % ver)

    st, body = req(API + "/releases/tags/" + tag)
    if st == 200:
        rel = body
        if notes_body:
            st2, _ = req(API + "/releases/%s" % rel["id"], "PATCH",
                         {"body": release_body, "name": "星集控 " + ver, "prerelease": pre})
            print("已同步发版文案到 Release 正文" if st2 == 200 else ("正文更新失败 %s" % st2))
    else:
        st, body = req(API + "/releases", "POST", {
            "tag_name": tag, "name": ("星集控 %s" % ver),
            "prerelease": pre, "draft": False,
            "body": release_body,
        })
        if st not in (200, 201):
            raise SystemExit("建 Release 失败 %s %s" % (st, body))
        rel = body

    st, assets = req(rel["assets_url"])
    existing = [a for a in assets if a["name"] == fname] if st == 200 else []
    if existing:
        print("已存在同名资产，删除后重传")
        req(API + "/releases/assets/%d" % existing[0]["id"], "DELETE")

    url = rel["upload_url"].split("{")[0] + "?name=" + fname
    ctype = mimetypes.guess_type(fname)[0] or "application/octet-stream"
    with open(exe, "rb") as f:
        st, body = req(url, "POST", raw=f.read(),
                       headers={"Content-Type": ctype, "Content-Length": str(os.path.getsize(exe))})
    if st not in (200, 201):
        raise SystemExit("上传失败 %s %s" % (st, str(body)[:300]))
    print("上传成功：" + body["browser_download_url"])
    gh_url = body["browser_download_url"]
    # GitHub 镜像候选（云端 ota-mirror.js 下发时会自动展开；这里只打印自验用）
    for pfx in ("https://gh-proxy.com/", "https://ghproxy.net/"):
        print("镜像地址：" + pfx + gh_url)

    # 登记 OTA 清单：云端只认清单 url，不登记 = 设备永远看不到这版。
    import hashlib, json, datetime
    h = hashlib.sha256()
    with open(exe, "rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
    sha = h.hexdigest()
    size = os.path.getsize(exe)
    now_iso = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.000Z")
    cloud = os.path.join(ROOT, "Stelarith-cloud")
    oj = os.path.join(cloud, "ota.json" if channel == "release" else "ota-dev.json")
    if channel == "dev" and not os.path.exists(oj):
        with open(oj, "w", encoding="utf-8") as f:
            json.dump({"products": {}}, f, ensure_ascii=False, indent=2)
    if os.path.exists(oj):
        with open(oj, "r", encoding="utf-8") as f:
            doc = json.load(f)
        doc.setdefault("products", {})["agent"] = {
            "version": ver, "url": gh_url, "sha256": sha, "size": size,
            "notes": "v" + ver, "mandatory": False,
        }
        with open(oj, "w", encoding="utf-8") as f:
            json.dump(doc, f, ensure_ascii=False, indent=2)
        print("已登记 %s → agent %s" % (os.path.basename(oj), ver))
    bj = os.path.join(cloud, "ota-builds.json")
    if os.path.exists(bj):
        with open(bj, "r", encoding="utf-8") as f:
            bdoc = json.load(f)
        key = "agent:%s:%s" % (ver, sha[:16])
        bdoc.setdefault("builds", {})[key] = {
            "product": "agent", "version": ver, "url": gh_url, "sha256": sha, "size": size,
            "notes": "v" + ver, "mandatory": False, "publishedAt": now_iso,
            # 发布构建必须显式写 manualTiers，否则云端 pickBuildFor 认为不对任何渠道可见
            "manualTiers": [channel],
        }
        with open(bj, "w", encoding="utf-8") as f:
            json.dump(bdoc, f, ensure_ascii=False, indent=2)
        print("已登记 ota-builds.json → " + key)
        print("⚠ 若云端用 CLOUD_DATA_DIR 副本清单，需把这两份 json 同步过去并重启云端才生效")


if __name__ == "__main__":
    main()