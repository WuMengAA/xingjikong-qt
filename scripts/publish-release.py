"""按仓库 VERSION 发一次 GitHub Release 并上传安装包。

唯一分发通道 = GitHub Release（用户 2026-12-15 点单：不许再用本机/内网地址）。
用法：
    python -X utf8 scripts/publish-release.py                # 用 VERSION、上传 dist 里同版本 exe
    python -X utf8 scripts/publish-release.py --dry-run
"""
import datetime
import importlib.util
import json
import mimetypes
import os
import subprocess
import sys
import time
import urllib.request
import urllib.error

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OWNER_REPO = "WuMengAA/xingjikong-qt"
API = "https://api.github.com/repos/" + OWNER_REPO
VAULT_SCRIPT = os.path.join(ROOT, "Stelarith-cloud", "scripts", "vault.py")
PROXY = "https://gh.245959623.xyz/" + OWNER_REPO + "/releases/download/"
UBUNTU_HOST = os.environ.get("STE_OTA_SYNC_HOST", "wumengaa@192.168.1.200")
UBUNTU_DIR = os.environ.get("STE_OTA_SYNC_DIR", "/home/wumengaa/stelarith-cloud-ubuntu")
UBUNTU_KEY = os.environ.get("STE_OTA_SYNC_KEY", r"C:\Users\Administrator\.ssh\id_ed25519_ubuntu")
PUBLIC_OTA = "https://xingjikong.245959623.xyz/api/public/ota"


def release_notes_plain(md):
    """发版 Markdown → 云端 notes 纯文本（更新简介）：保留小标题与条目，去掉 Markdown 标记。"""
    lines = []
    for raw in md.splitlines():
        s = raw.strip()
        if not s or s.startswith("# "):
            continue
        if s.startswith("### ") or s.startswith("## "):
            s = "【" + s.lstrip("#").strip() + "】"
        elif s.startswith("- "):
            s = "• " + s[2:].strip()
        s = s.replace("**", "").replace("`", "")
        lines.append(s)
    return "\n".join(lines).strip()[:2400]


def sync_public_cloud(cloud, channel, ver):
    """把本地 OTA 清单同步到公网 Ubuntu 云端并验证接口；不传 = 设备永远停在旧版。"""
    if os.environ.get("STE_OTA_SYNC", "1") == "0":
        print("STE_OTA_SYNC=0：跳过公网云端清单同步")
        return
    if not os.path.exists(UBUNTU_KEY):
        raise SystemExit("公网云端清单未同步：找不到 SSH 私钥 " + UBUNTU_KEY)
    names = ["ota.json" if channel == "release" else "ota-dev.json", "ota-builds.json"]
    local_files = [os.path.join(cloud, n) for n in names if os.path.exists(os.path.join(cloud, n))]
    stamp = datetime.datetime.now().strftime("%Y%m%d-%H%M%S")
    backup_cmd = (
        "cd %s && for f in %s; do [ -f \"$f\" ] && cp \"$f\" \"$f.bak-%s\"; done"
        % (UBUNTU_DIR, " ".join(names), stamp)
    )
    subprocess.run(["ssh", "-o", "BatchMode=yes", "-o", "ConnectTimeout=10", "-i", UBUNTU_KEY,
                    UBUNTU_HOST, backup_cmd], check=True)
    subprocess.run(["scp", "-o", "BatchMode=yes", "-o", "ConnectTimeout=10", "-i", UBUNTU_KEY]
                   + local_files + [UBUNTU_HOST + ":" + UBUNTU_DIR + "/"], check=True)
    # 增量补丁登记表与 .stp 文件也必须到公网，否则设备查 /api/ota/patch 永远为空。
    pdir = os.path.join(cloud, "data", "ota-patches")
    preg = os.path.join(cloud, "data", "ota-patches.json")
    if os.path.exists(preg):
        subprocess.run(["ssh", "-o", "BatchMode=yes", "-o", "ConnectTimeout=10", "-i", UBUNTU_KEY,
                        UBUNTU_HOST, "mkdir -p %s/data/ota-patches && ([ -f %s/data/ota-patches.json ] && cp %s/data/ota-patches.json %s/data/ota-patches.json.bak-%s || true)"
                        % (UBUNTU_DIR, UBUNTU_DIR, UBUNTU_DIR, UBUNTU_DIR, stamp)], check=True)
        patch_files = [preg] + sorted(os.path.join(pdir, n) for n in os.listdir(pdir)
                                       if n.endswith(".stp")) if os.path.isdir(pdir) else [preg]
        for pf in patch_files:
            target_dir = UBUNTU_DIR + ("/data/ota-patches/" if pf.endswith(".stp") else "/data/")
            subprocess.run(["scp", "-o", "BatchMode=yes", "-o", "ConnectTimeout=10", "-i", UBUNTU_KEY,
                            pf, UBUNTU_HOST + ":" + target_dir], check=True)
        # 公网 routes/ota.js 的更新历史默认读 ubuntu/patches.json；补丁登记表同步一份过去，
        # 否则 /api/ota/history 永远只有整包版本、没有补丁版本与简介。
        subprocess.run(["scp", "-o", "BatchMode=yes", "-o", "ConnectTimeout=10", "-i", UBUNTU_KEY,
                        preg, UBUNTU_HOST + ":" + UBUNTU_DIR + "/patches.json"], check=True)
        print("已同步公网云端补丁登记表与 %d 个补丁文件" % max(0, len(patch_files) - 1))
    probe = "%s?product=agent&channel=%s&t=%d" % (PUBLIC_OTA, channel, int(time.time()))
    with urllib.request.urlopen(probe, timeout=20) as r:
        doc = json.loads(r.read().decode("utf-8"))
    got = (doc.get("latest") or {}).get("version")
    if got != ver:
        raise SystemExit("公网 OTA 未生效：期望 %s，接口返回 %s（%s）" % (ver, got, probe))
    print("已同步公网云端 OTA 清单并验证：%s → agent %s" % (PUBLIC_OTA, ver))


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
    # 2026-12-26：主包精简到 30MB 后，FFmpeg 改为独立媒体扩展包；存在则同 Release 一并上传。
    media_exe = os.path.join(ROOT, "Stelarith-control-qt", "dist",
                             "stelarith-agent-media-setup-%s.exe" % ver)
    media_fname = os.path.basename(media_exe)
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
    if not os.path.exists(notes_path):
        raise SystemExit("缺少发版文案 docs/releases/%s.md；先写文案再发版，禁止同版本重发。" % ver)
    with open(notes_path, "r", encoding="utf-8") as f:
        notes_body = f.read().strip()
    if not notes_body:
        raise SystemExit("发版文案为空：docs/releases/%s.md" % ver)
    release_body = notes_body
    notes_text = release_notes_plain(notes_body)
    if not notes_text:
        raise SystemExit("发版文案无法生成更新简介：docs/releases/%s.md" % ver)

    st, body = req(API + "/releases/tags/" + tag)
    if st == 200:
        raise SystemExit("版本 %s 已发布（GitHub Release 已存在）；禁止同版本覆盖重发，请 bump 到新版本后再发。" % ver)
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
        raise SystemExit("资产 %s 已存在；禁止同版本重传，请 bump 到新版本后再发。" % fname)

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

    # 独立媒体扩展包（可选资产，不写进 OTA 清单；设备更新页/manual 下载用）
    if os.path.exists(media_exe):
        st, assets = req(rel["assets_url"])
        if st == 200 and any(a["name"] == media_fname for a in assets):
            raise SystemExit("资产 %s 已存在；禁止同版本重传，请 bump 到新版本后再发。" % media_fname)
        murl = rel["upload_url"].split("{")[0] + "?name=" + media_fname
        mtype = mimetypes.guess_type(media_fname)[0] or "application/octet-stream"
        with open(media_exe, "rb") as f:
            st, mbody = req(murl, "POST", raw=f.read(),
                            headers={"Content-Type": mtype,
                                     "Content-Length": str(os.path.getsize(media_exe))})
        if st not in (200, 201):
            raise SystemExit("上传媒体扩展包失败 %s %s" % (st, str(mbody)[:300]))
        print("上传媒体扩展包成功：" + mbody["browser_download_url"])
    else:
        print("提示：未找到 %s，本次 Release 只上传主安装包。" % media_fname)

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
            "notes": notes_text, "mandatory": False,
        }
        with open(oj, "w", encoding="utf-8") as f:
            json.dump(doc, f, ensure_ascii=False, indent=2)
        print("已登记 %s → agent %s" % (os.path.basename(oj), ver))
    bj = os.path.join(cloud, "ota-builds.json")
    if os.path.exists(bj):
        with open(bj, "r", encoding="utf-8") as f:
            bdoc = json.load(f)
        key = "agent:%s:%s" % (ver, sha[:16])
        old_entry = bdoc.setdefault("builds", {}).get(key) or {}
        bdoc["builds"][key] = {
            "product": "agent", "version": ver, "url": gh_url, "sha256": sha, "size": size,
            "notes": notes_text, "mandatory": False,
            "publishedAt": old_entry.get("publishedAt") or now_iso,
            # 发布构建必须显式写 manualTiers，否则云端 pickBuildFor 认为不对任何渠道可见
            "manualTiers": [channel],
        }
        with open(bj, "w", encoding="utf-8") as f:
            json.dump(bdoc, f, ensure_ascii=False, indent=2)
        print("已登记 ota-builds.json → " + key)
    # 线上设备连的是公网 Ubuntu 云端，不是本机 8788：清单必须一起同步并验接口。
    sync_public_cloud(cloud, channel, ver)


if __name__ == "__main__":
    main()