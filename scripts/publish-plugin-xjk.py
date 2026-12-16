"""上架一个 .xjk 插件包到 GitHub Release（与主程序同一条分发通道）。

唯一分发通道 = GitHub Release（用户 2026-12-15 点单：清单 url 不许写本机/内网地址）。
插件包与主程序安装包分开打 tag（`plugin-<id>-<version>`），互不干扰。
PAT 读取复用 scripts/publish-release.py 的 vault 实现，不在这里写第二套。

用法：
    python -X utf8 scripts/publish-plugin-xjk.py Stelarith-cloud/assets/plugins/tts-sherpa-0.2.1.xjk
    python -X utf8 scripts/publish-plugin-xjk.py <包> --dry-run
输出最后一行即 `browser_download_url`，直接填进 Stelarith-cloud/src/plugins.json 的 downloadUrl。
"""
import importlib.util
import json
import mimetypes
import os
import re
import sys
import urllib.request
import urllib.error

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PUBLISH_SCRIPT = os.path.join(ROOT, "scripts", "publish-release.py")


def gh():
    """借 publish-release.py 的 vault + req，避免两处各写一份取密钥的逻辑。"""
    spec = importlib.util.spec_from_file_location("pubmod", PUBLISH_SCRIPT)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def main():
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    dry = "--dry-run" in sys.argv
    if not args:
        raise SystemExit(__doc__)
    path = os.path.abspath(args[0])
    if not os.path.exists(path):
        raise SystemExit("包不存在：" + path)
    name = os.path.basename(path)
    m = re.match(r"^([a-z0-9][a-z0-9_.-]*)-([0-9][0-9A-Za-z.\-]*)\.xjk$", name)
    if not m:
        raise SystemExit("文件名须为 <id>-<version>.xjk（实得 %s）" % name)
    pid, ver = m.group(1), m.group(2)
    tag = "plugin-%s-%s" % (pid, ver)

    # 清单里的 sha256/size 必须与实物一致，否则客户端 verifyZipSha256 必失败（上架即校验）。
    import hashlib
    with open(path, "rb") as f:
        sha = hashlib.sha256(f.read()).hexdigest()
    size = os.path.getsize(path)
    reg = json.load(open(os.path.join(ROOT, "Stelarith-cloud", "src", "plugins.json"), encoding="utf-8"))
    entry = next((e for e in reg if e["id"] == pid), None)
    if entry:
        if entry.get("version") != ver:
            print("WARN 清单 version=%s 与包 version=%s 不一致" % (entry.get("version"), ver))
        if entry.get("sha256") and entry["sha256"] != sha:
            print("WARN 清单 sha256 与实包不符，请把 %s 写回清单" % sha)
        if entry.get("size") and entry["size"] != size:
            print("WARN 清单 size=%s 实包=%s" % (entry.get("size"), size))

    print("包 %s（%.2f MB）/ tag %s / sha256 %s" % (name, size / 1048576, tag, sha))
    if dry:
        return

    g = gh()
    st, body = g.req(g.API + "/releases/tags/" + tag)
    rel = body if st == 200 else None
    if rel is None:
        st, body = g.req(g.API + "/releases", "POST", {
            "tag_name": tag, "name": "插件 %s %s" % (pid, ver),
            "prerelease": False, "draft": False,
            "body": "星集控插件包（.%s 格式）。上架：scripts/publish-plugin-xjk.py。\n"
                    "目录规范与 manifest 字段见 Stelarith-control-qt/docs/插件包规范-xjk.md。"
                    % "xjk",
        })
        if st not in (200, 201):
            raise SystemExit("建 Release 失败 %s %s" % (st, str(body)[:400]))
        rel = body

    st, assets = g.req(rel["assets_url"])
    same = [a for a in assets if a["name"] == name] if st == 200 else []
    if same:
        print("同名资产已存在，删除重传")
        g.req(g.API + "/releases/assets/%d" % same[0]["id"], "DELETE")

    url = rel["upload_url"].split("{")[0] + "?name=" + name
    ctype = mimetypes.guess_type(name)[0] or "application/octet-stream"
    with open(path, "rb") as f:
        st, body = g.req(url, "POST", raw=f.read(),
                         headers={"Content-Type": ctype, "Content-Length": str(size)})
    if st not in (200, 201):
        raise SystemExit("上传失败 %s %s" % (st, str(body)[:400]))
    print("browser_download_url=" + body["browser_download_url"])
    print("sha256=" + sha)
    print("size=" + str(size))


if __name__ == "__main__":
    main()
