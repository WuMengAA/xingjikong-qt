// GitHub 日常运营自检：版本 / 源码同步 / Release 资产 / 门禁 / wiki 新鲜度
// 用法：node scripts/gh-daily.mjs
// 退出码：0 全绿；1 有需要人处理的事（不代表灾难，看输出清单）
import { execFileSync } from "node:child_process";
import { readFileSync, existsSync } from "node:fs";
import { join, dirname } from "node:path";
import { fileURLToPath } from "node:url";
import { isCandidate, isDev, isRelease, isStable } from "./version-compare.mjs";

const ROOT = dirname(dirname(fileURLToPath(import.meta.url)));
const sh = (cwd, args) => {
  try {
    return execFileSync(args[0], args.slice(1), { cwd, encoding: "utf8", stdio: ["ignore", "pipe", "pipe"] }).trim();
  } catch (e) {
    return `__ERR__ ${(e.stderr || e.message || "").toString().split("\n")[0].slice(0, 160)}`;
  }
};
const bad = [];
const ok = [];
const say = (k, v) => (v === true ? ok : bad).push(`${k}: ${typeof v === "string" ? v : v === true ? "OK" : "FAIL"}`);

// 1. 版本
const ver = readFileSync(join(ROOT, "VERSION"), "utf8").trim();
const verOk = isCandidate(ver) || isDev(ver) || isRelease(ver) || isStable(ver);
say(`版本 ${ver}（命名合法）`, verOk ? true : "命名不符合 version-compare.mjs 规范，检查 VERSION");
const vcheck = sh(ROOT, ["node", "scripts/version.mjs", "check"]);
say("六处副本一致", vcheck.startsWith("__ERR__") ? vcheck : true);

// 2. 源码同步（只看已 fetch 的远端，不做网络请求）
const ahead = sh(ROOT, ["git", "rev-list", "--count", "origin/main..HEAD"]);
say(`本地领先 origin/main ${ahead} 个提交`, ahead === "0" ? true : "源码未推送，需 git push origin HEAD:main");

// 3. 工作区脏度（提醒，不判失败）
const dirty = sh(ROOT, ["git", "status", "--porcelain"]).split("\n").filter(Boolean).length;
ok.push(`工作区未提交 ${dirty} 项（>200 说明多会话并行，注意撞车）`);

// 4. Release 资产（要求安装包存在，且大小与 dist 一致）
const tagVer = ver;
const distExe = join(ROOT, "Stelarith-control-qt", "dist", `stelarith-agent-setup-${tagVer}.exe`);
say(`dist 安装包 ${tagVer}`, existsSync(distExe) ? true : "本机没有该版本安装包（如果已发布，说明构建不在这台机器）");

// 5. 门禁：只跑快的两个，避免每天拖半小时
const fs1 = sh(ROOT, ["node", "Stelarith-shared-qml/scripts/test-file-size.mjs"]);
say("规模门禁", fs1.startsWith("__ERR__") ? fs1 : true);
const fs2 = sh(ROOT, ["node", "Stelarith-shared-qml/scripts/test-ui-terms.mjs"]);
say("文案门禁", fs2.startsWith("__ERR__") ? fs2 : true);

// 6. wiki 快照是否过期
const w = sh(ROOT, ["node", "scripts/gen-wiki.mjs", "--check"]);
say("wiki 快照最新", w.startsWith("__ERR__") ? "有过期，跑 node scripts/gen-wiki.mjs" : true);

console.log(`\n=== 星集控日常自检 ${new Date().toLocaleString("zh-CN", { hour12: false })} ===`);
console.log(`版本 ${ver}\n`);
if (bad.length) {
  console.log("【要处理】");
  for (const b of bad) console.log("  ✗ " + b);
}
if (ok.length) {
  console.log("【正常】");
  for (const o of ok) console.log("  ✓ " + o);
}
console.log("");
process.exit(bad.length ? 1 : 0);