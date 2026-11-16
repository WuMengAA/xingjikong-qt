// arc 实验层离屏渲染探针（v0.6.72-arc-lab · 设备中心版）
// 真起 qml.exe + offscreen/software；逐屏抓 PNG，并读 QML 文本树断言「画了什么」。
// 中文经 charCodeAt 十六进制回传，避开 Windows 控制台编码。
// 用法：node scripts/_arclab_render_probe.mjs [--out D:/Stelarith/_demo/_arclab_probe]
import { spawnSync } from "node:child_process";
import { createHash } from "node:crypto";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const iOut = process.argv.indexOf("--out");
const OUT = iOut >= 0 ? process.argv[iOut + 1] : path.join(ROOT, "build", "_arclab_probe");
fs.mkdirSync(OUT, { recursive: true });

const QML = process.env.QT_QML_EXE || "D:/QTqwq/6.12.0/msvc2022_64/bin/qml.exe";
const cases = [
  ["control", path.join(ROOT, "Stelarith-control-qt", "qml", "arclab")],
  ["viewer",  path.join(ROOT, "Stelarith-viewer-qt",  "qml", "arclab")],
];
const SCREENS = ["device", "campus", "content", "access", "adapt", "upstream"];
const SYNC_FILES = [
  "ArcLabShell.qml", "ArcLabHome.qml", "ArcLabHomeData.js", "ArcLabCampus.qml",
  "ArcLabContent.qml", "ArcLabAccess.qml", "ArcLabAdaptation.qml", "ArcLabScope.qml", "ArcLabData.js"
];
const HOST = "import QtQuick 2.15\nimport QtQuick.Window 2.15\nimport \"__FILEURL__\" as Lab\nWindow {\n    width: 1280; height: 760; visible: true\n    title: \"arclab render probe\"\n    property int idx: 0\n    property var screens: [\"device\", \"campus\", \"content\", \"access\", \"adapt\", \"upstream\"]\n    property string shotPrefix: \"__SHOT_PREFIX__\"\n    Lab.ArcLabShell {\n        id: lab\n        width: parent.width\n        height: parent.height\n        snapshot: ({ online: true, deviceName: \"N7-20091211\", role: \"本机独立运行\", campusName: \"\", totalDomains: 17, campusServers: [{ name: \"渭南市华州区咸林中学校区\", base: \"https://control.245959623.xyz\" }, { name: \"备用校区服务\", base: \"https://campus.example.edu.cn\" }], classContents: [{ kind: \"课表\", title: \"本班课表\", source: \"专人系统\", scope: \"本班\", state: \"待接收\", at: \"—\" }, { kind: \"通知\", title: \"班级通知\", source: \"校区服务\", scope: \"本班\", state: \"已收到\", at: \"09:10\" }, { kind: \"组件配置\", title: \"大屏组件方案\", source: \"校区服务\", scope: \"本班\", state: \"已收到\", at: \"09:12\" }] })\n    }\n    function enc(s) {\n        var a = [];\n        for (var i = 0; i < s.length; ++i) a.push(s.charCodeAt(i).toString(16));\n        return a.join(\",\");\n    }\n    function walk(o, d, vis, out, names, seen) {\n        if (!o || d > 16 || seen.indexOf(o) !== -1) return;\n        seen.push(o);\n        var v = vis && o.visible !== false;\n        if (v && o.text !== undefined) out.push(String(o.text));\n        if (v && o.objectName !== undefined && String(o.objectName) !== \"\") names.push(String(o.objectName));\n        var kids = o.children || [];\n        for (var i = 0; i < kids.length; ++i) walk(kids[i], d + 1, v, out, names, seen);\n        var dm = o.data || [];\n        for (var j = 0; j < dm.length; ++j) walk(dm[j], d + 1, v, out, names, seen);\n    }\n    function collect() {\n        var out = [], names = [];\n        walk(lab, 0, true, out, names, []);\n        return { t: out.join(\" | \"), n: names.join(\"|\") };\n    }\n    function capture() {\n        var key = screens[idx];\n        var c = collect();\n        console.log(\"SCREEN_KEY\", key);\n        console.log(\"TEXTS_HEX\", enc(c.t));\n        console.log(\"NAMES_HEX\", enc(c.n));\n        lab.grabToImage(function (res) {\n            var target = shotPrefix + \"_\" + key + \".png\";\n            res.saveToFile(target);\n            idx++;\n            if (idx < screens.length) {\n                lab.screen = screens[idx];\n                timer.restart();\n            } else {\n                console.log(\"PROBE_DONE\");\n                Qt.quit();\n            }\n        });\n    }\n    Timer { id: timer; interval: 500; repeat: false; running: true; onTriggered: capture() }\n    Component.onCompleted: { lab.screen = screens[0]; }\n}\n";
const dec = (h) => h ? h.split(",").map(x => String.fromCharCode(parseInt(x, 16))).join("") : "";
const digest = (p) => createHash("sha256").update(fs.readFileSync(p)).digest("hex");
const src = (dir, f) => fs.readFileSync(path.join(dir, f), "utf8");

let PASS = 0, FAIL = 0;
const ck = (name, ok, extra) => { if (ok) { PASS++; console.log("  PASS", name); } else { FAIL++; console.log("  FAIL", name, extra || ""); } };

ck("qml.exe 存在", fs.existsSync(QML), QML);
const shaByTag = {};
for (const [tag, dir] of cases) {
  console.log("=== " + tag + " ===");
  ck(tag + " LICENSE 随副本", fs.existsSync(path.join(dir, "LICENSE")));
  ck(tag + " UPSTREAM-README.md 随副本", fs.existsSync(path.join(dir, "UPSTREAM-README.md")));
  ck(tag + " 旧课表矩阵组件已移除", !fs.existsSync(path.join(dir, "ArcLabCoverage.qml")) && !fs.existsSync(path.join(dir, "ArcLabDayparts.qml")));
  const fileUrl = "file:///" + dir.split(path.sep).join("/");
  const prefix = path.join(OUT, tag).split(path.sep).join("/");
  const host = HOST.split("__FILEURL__").join(fileUrl).split("__SHOT_PREFIX__").join(prefix);
  const qmlFile = path.join(OUT, "probe_" + tag + ".qml");
  fs.writeFileSync(qmlFile, host, "utf8");
  for (const key of SCREENS) { try { fs.unlinkSync(prefix + "_" + key + ".png"); } catch (e) {} }
  const env = Object.assign({}, process.env, {
    QT_QPA_PLATFORM: "offscreen",
    QT_QUICK_BACKEND: "software",
    QT_QPA_FONTDIR: process.env.QT_QPA_FONTDIR || "C:/Windows/Fonts",
    QML_DISABLE_DISK_CACHE: "1",
    QT_FORCE_STDERR_LOGGING: "1",
    QT_LOGGING_TO_CONSOLE: "1",
    PYTHONIOENCODING: "utf-8",
  });
  const r = spawnSync(QML, [qmlFile], { env, encoding: "utf8", timeout: 90000, maxBuffer: 24 * 1024 * 1024, cwd: OUT });
  const so = (r.stdout || "") + "\n" + (r.stderr || "");
  const keys = Array.from(so.matchAll(/SCREEN_KEY ([a-z]+)/g), m => m[1]);
  const hexLines = Array.from(so.matchAll(/TEXTS_HEX ([0-9a-f,]*)/g), m => dec(m[1] || ""));
  const nameLines = Array.from(so.matchAll(/NAMES_HEX ([0-9a-f,]*)/g), m => dec(m[1] || ""));
  const names = nameLines.join("|");
  const byKey = {};
  for (let i = 0; i < keys.length && i < hexLines.length; ++i) byKey[keys[i]] = hexLines[i];
  ck(tag + " qml.exe 退出 0", r.status === 0, "status=" + r.status + " signal=" + r.signal + " " + so.split("\n").slice(-8).join(" | "));
  ck(tag + " 六个屏都真实例化", keys.join(",") === SCREENS.join(","), keys.join(","));
  ck(tag + " 无运行时错误", !/TypeError|is not installed|Unsupported image format|QML Image: Error decoding|is not a type|ReferenceError/.test(so), so.split("\n").slice(-8).join(" | "));
  ck(tag + " 六张截图都生成", SCREENS.every(k => fs.existsSync(prefix + "_" + k + ".png") && fs.statSync(prefix + "_" + k + ".png").size > 10000), SCREENS.map(k => k + ":" + (fs.existsSync(prefix + "_" + k + ".png") ? fs.statSync(prefix + "_" + k + ".png").size : "MISSING")).join(" "));
  ck(tag + " 设备页口径正确", (byKey.device || "").includes("设备运行首页") && (byKey.device || "").includes("不绑定账号") && (byKey.device || "").includes("随时可注册绑定校区") && (byKey.device || "").includes("接受班级相关内容"), (byKey.device || "").slice(0, 80));
  ck(tag + " 设备页没有上游商业文案", !/How the business did|Revenue|This period|Previous period/.test(byKey.device || ""));
  ck(tag + " 校区页显示服务端清单", (byKey.campus || "").includes("绑定校区") && (byKey.campus || "").includes("发起校区绑定") && (byKey.campus || "").includes("渭南市华州区咸林中学校区"), (byKey.campus || "").slice(0, 80));
  ck(tag + " 内容页显示班级相关内容", (byKey.content || "").includes("班级内容") && (byKey.content || "").includes("课表") && (byKey.content || "").includes("组件配置") && (byKey.content || "").includes("课表由专人系统下发"), (byKey.content || "").slice(0, 80));
  ck(tag + " 接入页写清最小权限", (byKey.access || "").includes("接入边界") && (byKey.access || "").includes("老师扫码") && (byKey.access || "").includes("超管 / 批量"), (byKey.access || "").slice(0, 80));
  ck(tag + " 验收页写清 5/17", (byKey.adapt || "").includes("5 / 17") && (byKey.adapt || "").includes("29.4%") && (byKey.adapt || "").includes("真实例化"), (byKey.adapt || "").slice(0, 80));
  ck(tag + " 上游模板保留原貌", (byKey.upstream || "").includes("How the business did") && (byKey.upstream || "").includes("Revenue") && !(byKey.upstream || "").includes("设备运行首页"), (byKey.upstream || "").slice(0, 80));
  const backCounts = nameLines.map(x => x.split("|").filter(y => y === "arclab.back").length);
  ck(tag + " 每个屏顶栏返回按钮唯一", backCounts.length === SCREENS.length && backCounts.every(n => n === 1), "counts=" + backCounts.join(","));
  const namesByKey = {};
  for (let i = 0; i < keys.length && i < nameLines.length; ++i) namesByKey[keys[i]] = nameLines[i];
  ck(tag + " 五页对象名各自齐全", ["device", "campus", "content", "access", "adapt"].every(k => (namesByKey[k] || "").includes("arclab.page." + k)), JSON.stringify(namesByKey).slice(0, 160));
  ck(tag + " 数据桥不含旧课表口径", !/22 个班|12 份课表|10 班未绑定|timetableCount|unboundCount/.test(src(dir, "ArcLabHomeData.js") + src(dir, "ArcLabData.js") + src(dir, "ArcLabShell.qml")));
  ck(tag + " 所有实验层文件不超红线", SYNC_FILES.every(f => src(dir, f).split("\n").length <= (f.endsWith(".js") ? 600 : 200)), SYNC_FILES.map(f => f + ":" + src(dir, f).split("\n").length).join(" "));
  shaByTag[tag] = {};
  for (const key of SCREENS) {
    const p = prefix + "_" + key + ".png";
    if (fs.existsSync(p)) shaByTag[tag][key] = digest(p);
    console.log("  PNG", key, fs.existsSync(p) ? fs.statSync(p).size + "B" : "MISSING", p);
  }
}
for (const key of SCREENS) ck("两端 " + key + " 截图逐像素一致", shaByTag.control[key] && shaByTag.viewer[key] && shaByTag.control[key] === shaByTag.viewer[key], (shaByTag.control[key] || "").slice(0, 16) + " vs " + (shaByTag.viewer[key] || "").slice(0, 16));
const [cDir, vDir] = cases.map(c => c[1]);
ck("两端实验层文件逐字节一致", SYNC_FILES.every(f => fs.readFileSync(path.join(cDir, f)).equals(fs.readFileSync(path.join(vDir, f)))));
console.log("ARCLAB_RENDER PASS " + PASS + " / FAIL " + FAIL);
process.exit(FAIL ? 1 : 0);
