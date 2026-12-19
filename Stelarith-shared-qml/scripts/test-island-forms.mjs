#!/usr/bin/env node
/**
 * 灵动岛形态清单门禁（2026-12-19 收敛版）
 *
 * 现行只有 3 种形态：capsule / centered / fullscreen；banner / mini 已废止，
 * 老 kind 必须落 Centered。本门禁盯住 C++ 枚举、桥字符串、QML 面组件三方一致。
 * 用法：node scripts/test-island-forms.mjs
 */
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const REPO = path.join(ROOT, "..");
const ISLAND_H = path.join(REPO, "Stelarith-control-qt", "src", "island", "island.h");
const ISLAND_CPP = path.join(REPO, "Stelarith-control-qt", "src", "island", "island.cpp");
const BRIDGE_CPP = path.join(REPO, "Stelarith-control-qt", "src", "island", "island_bridge.cpp");
const MAIN_CPP = path.join(REPO, "Stelarith-control-qt", "src", "main.cpp");
const NOTIFY_ENTRY_CPP = path.join(REPO, "Stelarith-control-qt", "src", "notify", "notify_entry.cpp");
const THEME_QML = path.join(ROOT, "island", "IslandTheme.qml");
const NOTICE_SPEC_QML = path.join(ROOT, "island", "IslandNoticeSpec.qml");
const ROOT_QML = path.join(ROOT, "island", "IslandRoot.qml");
const CARD_QML = path.join(ROOT, "island", "IslandCardFace.qml");
const FULL_QML = path.join(ROOT, "island", "IslandFullscreenFace.qml");
const NOTICE_CARD_QML = path.join(ROOT, "island", "IslandNoticeCard.qml");
const LOTTERY_QML = path.join(ROOT, "island", "LotteryNoticeCard.qml");
const SURFACE_QML = path.join(ROOT, "island", "IslandSurface.qml");

let pass = 0;
const fails = [];
function t(name, fn) {
  try { fn(); pass++; console.log(`  PASS  ${name}`); }
  catch (e) { fails.push(name); console.log(`  FAIL  ${name}\n        ${e.message}`); }
}
function ok(cond, label) { if (!cond) throw new Error(label || "断言失败"); }
const read = (p) => {
  if (!fs.existsSync(p)) throw new Error(`文件不存在：${p}`);
  return fs.readFileSync(p, "utf8");
};
function stripComments(src) {
  return src.replace(/\/\*[\s\S]*?\*\//g, "").replace(/(^|[^:])\/\/.*$/gm, "$1");
}

const hSrc = stripComments(read(ISLAND_H));
const cppSrc = stripComments(read(ISLAND_CPP));
const bridgeSrc = stripComments(read(BRIDGE_CPP));
const mainSrc = stripComments(read(MAIN_CPP));
const kindSrc = stripComments(read(NOTIFY_ENTRY_CPP)) + "\n" + mainSrc;
const rootQml = stripComments(read(ROOT_QML));
const themeQml = stripComments(read(THEME_QML));
const specQml = stripComments(read(NOTICE_SPEC_QML));

const enumMatch = hSrc.match(/enum class Form\s*\{([^}]*)\}/);
ok(enumMatch, "island.h 里找不到 `enum class Form { … }`");
const forms = enumMatch[1].split(",").map((s) => s.trim()).filter(Boolean);
const EXPECT = { Capsule: "capsule", Centered: "centered", Fullscreen: "fullscreen" };

t("Form 枚举只剩 capsule/centered/fullscreen 三档", () => {
  ok(forms.length === 3, `枚举档位不是 3 个：${forms.join(", ")}`);
  for (const k of Object.keys(EXPECT)) ok(forms.includes(k), `枚举缺档：${k}`);
  for (const dead of ["Banner", "Mini"]) ok(!forms.includes(dead), `已废止的 ${dead} 不应在枚举里`);
});

t("island_bridge::form() 为每档给出对应字符串", () => {
  for (const [cls, str] of Object.entries(EXPECT)) {
    if (cls === "Capsule") continue;
    const re = new RegExp(`case\\s+IslandOverlay::Form::${cls}\\s*:\\s*return\\s+QStringLiteral\\("${str}"\\)`);
    ok(re.test(bridgeSrc), `island_bridge.cpp 没把 Form::${cls} 映射成 "${str}"`);
  }
  const returns = [...bridgeSrc.matchAll(/case\s+IslandOverlay::Form::\w+\s*:\s*return\s+QStringLiteral\("([a-z]+)"\)/g)].map((m) => m[1]);
  const allowed = new Set(Object.values(EXPECT));
  ok(returns.every((s) => allowed.has(s)), `bridge 返回了未登记形态串：${returns.join(", ")}`);
});

t("已废止的 Banner/Mini 面组件文件、分支、手绘常量已删除", () => {
  for (const f of ["IslandBannerFace.qml", "IslandMiniFace.qml"]) {
    ok(!fs.existsSync(path.join(ROOT, "island", f)), `死文件仍在：${f}`);
  }
  for (const bad of ["Form::Banner", "Form::Mini", "paintCompactForm", "kBannerPadX", "kMiniBox", "IslandBannerFace", "IslandMiniFace", "_compactForm", "_miniOrb"]) {
    ok(!cppSrc.includes(bad) && !rootQml.includes(bad), `残留已废止引用：${bad}`);
  }
  ok(!/_formKind\s*===\s*"(banner|mini)"/.test(rootQml), "IslandRoot.qml 仍在判定 banner/mini");
});

t("IslandRoot 只判 centered/fullscreen 两档大卡片", () => {
  for (const s of ["centered", "fullscreen"]) {
    ok(new RegExp(`_formKind\\s*===\\s*"${s}"`).test(rootQml), `缺 _formKind === "${s}" 判定`);
  }
  const m = rootQml.match(/readonly\s+property\s+bool\s+_bigForm\s*:\s*([\s\S]{0,200}?)\n\s*readonly/);
  ok(m, "找不到 _bigForm 定义");
  for (const s of ["centered", "fullscreen"]) ok(m[1].includes(`"${s}"`), `_bigForm 没包含 "${s}"`);
});

t("胶囊内容在大卡片形态下让位", () => {
  ok(/visible:\s*!root\._idle\s*&&\s*!root\._bigForm\s*&&\s*!root\._panelOn/.test(rootQml),
    "胶囊内容容器没按 _bigForm 让位");
  ok(/showActions:\s*root\._showActionsNow\s*&&\s*!root\._bigForm/.test(rootQml),
    "根级动作行没在大卡片下让位");
});

t("CardFace/FullscreenFace 存在、实例化、绑到对应形态串并接 fireAction", () => {
  for (const [file, id, str] of [[CARD_QML, "IslandCardFace", "centered"], [FULL_QML, "IslandFullscreenFace", "fullscreen"]]) {
    const src = stripComments(read(file));
    const inst = new RegExp(id + "\\s*\\{[\\s\\S]{0,900}?visible:\\s*root\\._formKind\\s*===\\s*\"" + str + "\"");
    ok(inst.test(rootQml), `IslandRoot.qml 没实例化 ${id} 或没绑到 "${str}"`);
    ok(/fireAction/.test(src), `${path.basename(file)} 没接 bridgeRef.fireAction`);
  }
});

t("线上 kind 映射只剩三档，旧 banner/mini 落 Centered", () => {
  ok(/kind\s*==\s*QLatin1String\("island"\)\s*\)\s*f\s*=\s*IslandOverlay::Form::Capsule/.test(kindSrc), "kind=island 没映射 Capsule");
  ok(/kind\s*==\s*QLatin1String\("fullscreen"\)\s*\)\s*f\s*=\s*IslandOverlay::Form::Fullscreen/.test(kindSrc), "kind=fullscreen 没映射 Fullscreen");
  ok(!/IslandOverlay::Form::Banner|IslandOverlay::Form::Mini/.test(kindSrc), "notify_entry/main 仍在映射 Banner/Mini");
  ok(/IslandOverlay::Form\s+f\s*=\s*IslandOverlay::Form::Centered/.test(kindSrc), "未知 kind 默认值不是 Centered");
  const style = stripComments(read(path.join(REPO, "Stelarith-control-qt", "src", "notify", "NotifyStyle.h")));
  ok(!/kind\s*==\s*QLatin1String\("(banner|mini)"\)/.test(style), "NotifyStyle 仍把旧 kind 映射成 banner/mini");
  ok(/kind\s*==\s*QLatin1String\("island"\)[\s\S]{0,200}QLatin1String\("fullscreen"\)[\s\S]{0,200}QStringLiteral\("centered"\)/.test(style),
    "formOfKind 默认不是 centered");
});

t("外壳圆角只用三档 + G2 容器约束", () => {
  const m = rootQml.match(/id:\s*shell[\s\S]{0,1400}?radius:\s*([\s\S]*?)\n\s*(?:fillColor)/);
  ok(m, "找不到 shell.radius 表达式");
  for (const s of ["centered", "fullscreen"]) ok(m[1].includes(`"${s}"`), `shell.radius 缺 "${s}" 档`);
  ok(!/"(banner|mini)"/.test(m[1]), "shell.radius 仍残留 banner/mini");
  ok(/IslandSurface\s*\{\s*\n\s*id:\s*shell/.test(rootQml), "外壳不是 IslandSurface");
  const surface = stripComments(read(SURFACE_QML));
  ok(!/import\s+QtQuick\.Shapes/.test(surface), "IslandSurface 引入 QtQuick.Shapes");
  ok(/Canvas\s*\{/.test(surface), "IslandSurface 不用 Canvas");
  ok(/superness/.test(surface), "IslandSurface 没有 superness");
});

t("通知统一语义层：IslandNoticeSpec 单一真源，Theme 挂 notice，通知面不再各写 severity 分支", () => {
  ok(/IslandNoticeSpec\s*\{\s*id:\s*noticeSpec/.test(themeQml), "IslandTheme.qml 没挂接 IslandNoticeSpec");
  for (const fn of ["style", "accent", "soft", "ink", "inkSub"]) {
    ok(new RegExp(`function\\s+${fn}\\s*\\(`).test(specQml), `IslandNoticeSpec.qml 缺 ${fn}`);
  }
  ok(/noticeStyles|styles\s*:/.test(specQml), "IslandNoticeSpec.qml 缺档位样式表");
  const notice = stripComments(read(NOTICE_CARD_QML));
  ok(/th\.notice\.style\(/.test(notice) && /th\.notice\.accent\(/.test(notice) && /th\.notice\.soft\(/.test(notice),
    "IslandNoticeCard.qml 没走统一语义层");
  ok(!/readonly property var styles\s*:/.test(notice), "IslandNoticeCard.qml 仍保留本地 styles 表");
  const card = stripComments(read(CARD_QML));
  const full = stripComments(read(FULL_QML));
  ok(/th\.notice\.accent\(/.test(card), "IslandCardFace.qml 没走 notice.accent");
  ok(!/severity === "urgent"/.test(card), "IslandCardFace.qml 仍有本地 severity 分支");
  ok(/th\.notice\.ink\(/.test(full) && /th\.notice\.inkSub\(/.test(full), "IslandFullscreenFace.qml 没走 notice.ink/inkSub");
  ok(!/onDeep/.test(full), "IslandFullscreenFace.qml 仍保留本地 _onDeep 判定");
  const lottery = stripComments(read(LOTTERY_QML));
  ok(/th\.notice\.soft\(/.test(lottery), "LotteryNoticeCard.qml 没走 notice.soft");
  ok(/function\s+canonical\s*\(/.test(specQml) && /warning/.test(specQml) && /emergency/.test(specQml),
    "IslandNoticeSpec.qml 缺旧 severity 别名归一");
  ok(!/severityColor\(/.test(rootQml), "IslandRoot.qml 仍在直接调 severityColor，没走 notice.accent");
  ok(/root\.th\.notice\.accent\(root\._severity\)/.test(rootQml), "IslandRoot.qml 全屏底色/顶部条没走 notice.accent");
  const notifyFx = stripComments(read(path.join(ROOT, "island", "IslandNotifyFx.qml")));
  ok(/noticeSpec\.accent\(fx\.severity\)/.test(notifyFx) && !/severityColor\(/.test(notifyFx),
    "IslandNotifyFx.qml 颜色没走 IslandNoticeSpec");
  const morph = stripComments(read(path.join(ROOT, "island", "IslandMorph.qml")));
  ok(/morph\.th\.notice\.accent\("urgent"\)/.test(morph) && !/severityColor\(/.test(morph),
    "IslandMorph.qml alert 颜色没走 notice.accent");
  const bell = stripComments(read(path.join(ROOT, "island", "IslandBellButton.qml")));
  ok(/noticeSpec\.accent\("urgent"\)/.test(bell) && !/#E24B4A/.test(bell),
    "IslandBellButton.qml 角标颜色没走 notice.accent");
});

console.log(`\n════ ${pass} 通过 / ${fails.length} 失败 ════`);
if (fails.length) {
  console.log("失败项：" + fails.join(" / "));
  process.exit(1);
}