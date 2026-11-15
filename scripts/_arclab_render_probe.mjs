// arc 实验层离屏渲染探针（v0.6.72-arc-lab）
// 真起 qml.exe + offscreen/software，抓两端 ArcLabShell 的 PNG 并断言一致。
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
const HOST = "import QtQuick 2.15\nimport QtQuick.Window 2.15\nimport \"__FILEURL__\" as Lab\nWindow {\n    width: 1280; height: 760; visible: true\n    title: \"arclab render probe\"\n    Lab.ArcLabShell {\n        id: lab; width: parent.width; height: parent.height\n        snapshot: ({ online: true, schoolName: \"渭南市华州区咸林中学校区\", classCount: 12, timetableCount: 12, deviceName: \"N7-20091211\", role: \"本机独立运行\" })\n    }\n    Timer {\n        interval: 1200; repeat: false; running: true\n        onTriggered: lab.grabToImage(function (res) {\n            var ok = res.saveToFile(\"__SHOT__\");\n            console.log(\"GRAB_RESULT\", ok);\n            Qt.quit();\n        })\n    }\n}\n";

let PASS = 0, FAIL = 0;
const ck = (name, ok, extra) => { if (ok) { PASS++; console.log("  PASS", name); } else { FAIL++; console.log("  FAIL", name, extra || ""); } };

ck("qml.exe 存在", fs.existsSync(QML), QML);
const sha = [];
for (const [tag, dir] of cases) {
  console.log("=== " + tag + " ===");
  ck(tag + " LICENSE 随副本", fs.existsSync(path.join(dir, "LICENSE")));
  ck(tag + " UPSTREAM-README.md 随副本", fs.existsSync(path.join(dir, "UPSTREAM-README.md")));
  const fileUrl = "file:///" + dir.split(path.sep).join("/");
  const shot = path.join(OUT, tag + ".png").split(path.sep).join("/");
  const host = HOST.split("__FILEURL__").join(fileUrl).split("__SHOT__").join(shot);
  const qmlFile = path.join(OUT, "probe_" + tag + ".qml");
  fs.writeFileSync(qmlFile, host, "utf8");
  try { fs.unlinkSync(shot); } catch (e) {}
  const env = Object.assign({}, process.env, {
    QT_QPA_PLATFORM: "offscreen",
    QT_QUICK_BACKEND: "software",
    QT_QPA_FONTDIR: process.env.QT_QPA_FONTDIR || "C:/Windows/Fonts",
    QML_DISABLE_DISK_CACHE: "1",
    PYTHONIOENCODING: "utf-8",
  });
  const r = spawnSync(QML, [qmlFile], { env, encoding: "utf8", timeout: 90000, maxBuffer: 16 * 1024 * 1024, cwd: OUT });
  const so = (r.stdout || "") + "\n" + (r.stderr || "");
  ck(tag + " qml.exe 退出 0", r.status === 0, "status=" + r.status + " signal=" + r.signal);
  ck(tag + " PNG 生成且非空", fs.existsSync(shot) && fs.statSync(shot).size > 10000, shot);
  ck(tag + " 无运行时错误", !/TypeError|is not installed|Unsupported image format|QML Image: Error decoding|is not a type/.test(so), so.split("\n").slice(-6).join(" | "));
  if (fs.existsSync(shot)) sha.push(createHash("sha256").update(fs.readFileSync(shot)).digest("hex"));
  console.log("  PNG", fs.existsSync(shot) ? fs.statSync(shot).size + "B" : "MISSING", shot);
}
ck("两端渲染逐像素一致", sha.length === 2 && sha[0] === sha[1], sha.map(x => x.slice(0, 16)).join(" vs "));
console.log("ARCLAB_RENDER PASS " + PASS + " / FAIL " + FAIL);
process.exit(FAIL ? 1 : 0);
