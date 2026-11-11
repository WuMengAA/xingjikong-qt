#!/usr/bin/env node
// 变更契约门禁（第 15 件 · 2026-11-12 立）
//
// 它守什么：用户 2026-11-12 原话「首当其冲的就是没有明确的修改规范，我让你干什么就干什么，
// 千万不要忽略问题细节，先思考为什么需要这么做，怎么做的预期效果怎么样再执行。」
// AGENTS.md §0-§10 规则齐备，但「改之前先想清楚」与「漏了会响」一直是空的。
// 规范写在文档里就等于没有 —— 所以这里把 ai-docs/docs/星集控-修改规范-变更四问
// 的「收工契约」变成可执行断言：新提交 message 缺【改动清单】【行为差异】
// 【验证证据】【未验证】任一段，或正文过短，一律判红并指名缺哪段。
//
// 为什么只拦新增（ds-lessons）：历史薄提交已普遍存在，一刀切回溯会让门禁第一天全红，
// 结局必然是被关掉。故按 fixtures/change-contract-baseline.json 钉死祖父基线，
// 只检查 baseline..HEAD 的新提交，历史一律豁免。
//
// 诚实边界：机器查不到「四问有没有真想过」「探针有没有真跑到屏幕上」。
// 本门禁只查规范本体未被掏空 + 新提交 message 四段 + 不薄，不夸大。
//
// 用法：node scripts/test-change-contract.mjs            （全量检查）
//       node scripts/test-change-contract.mjs --self-test （证明门禁有效）
// 退出码：0 全过 / 1 有违规
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { spawnSync } from "node:child_process";

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const REPO = path.resolve(ROOT, "..");
const SPEC = path.join(REPO, "ai-docs/docs/星集控-修改规范-变更四问-2026-11-12.md");
const FIXTURE_ARG = process.argv.find(a => a.startsWith("--fixture="));
const FIXTURE = FIXTURE_ARG ? path.resolve(FIXTURE_ARG.slice("--fixture=".length))
                           : path.join(ROOT, "scripts/fixtures/change-contract-baseline.json");

const SECTIONS = [
  ["改动清单", /【改动清单/],
  ["行为差异", /【行为差异/],
  ["验证证据", /【验证证据/],
  ["未验证",   /【未验证/],
];
const MIN_LEN = 300;
const SPEC_ANCHORS = [
  "变更四问", "为什么需要", "怎么做", "预期效果", "不做什么",
  "细节清单", "收工契约", "强制表", "诚实边界", "MUST",
  "D1", "D10", "RFC 2119", "adr.github.io", "Chesterton",
];

let pass = 0;
const fails = [];
function ok(cond, msg) { if (!cond) throw new Error(msg); }
function t(name, fn) {
  try { fn(); pass++; }
  catch (e) { fails.push(name + "：" + e.message); }
}

function checkMessage(body) {
  const missing = [];
  for (const [label, re] of SECTIONS) if (!re.test(body)) missing.push(label);
  const len = Array.from(body).length;
  const thin = len < MIN_LEN;
  return { ok: missing.length === 0 && !thin, missing, thin, len };
}
function specOk(text) {
  for (const a of SPEC_ANCHORS) if (!text.includes(a)) return { ok: false, missing: "缺锚点「" + a + "」" };
  if (text.includes(String.fromCharCode(13))) return { ok: false, missing: "含 CRLF（规范要求全 LF）" };
  return { ok: true };
}
function repoDir(key) { return key === "." ? REPO : path.join(REPO, key); }
function gitLogBody(sha, key) {
  const r = spawnSync("git", ["-C", repoDir(key), "log", "-1", "--format=%B", sha],
    { encoding: "utf8", maxBuffer: 8 * 1024 * 1024 });
  ok(r.status === 0, "git log 读提交 " + sha + " 失败：" + (r.stderr || "").slice(0, 160));
  return r.stdout.trimEnd();
}
function newCommitBodies(key, baseline) {
  const r = spawnSync("git", ["-C", repoDir(key), "log", "--format=%B%x00", baseline + "..HEAD"],
    { encoding: "utf8", maxBuffer: 16 * 1024 * 1024 });
  ok(r.status === 0, "git log 扫描新提交失败：" + (r.stderr || "").slice(0, 160));
  return r.stdout.split(String.fromCharCode(0)).map(s => s.trim()).filter(Boolean);
}

const fixture = JSON.parse(fs.readFileSync(FIXTURE, "utf8"));
const spec = fs.readFileSync(SPEC, "utf8");

if (process.argv.includes("--self-test")) {
  // A：真实历史薄提交必须判红（逐字从 git blob 读，不是编造样本）
  for (const s of fixture.thinSamples) {
    const body = gitLogBody(s.sha, s.repo);
    t("A 薄提交判红 " + s.sha.slice(0, 8), () => {
      const r = checkMessage(body);
      ok(!r.ok, "没判红（len=" + r.len + "）");
      ok(r.missing.length > 0, "缺段列表为空却判红，来源不明");
    });
  }
  // B：真实合规提交必须判绿
  for (const s of fixture.goodSamples) {
    const body = gitLogBody(s.sha, s.repo);
    t("B 合规提交判绿 " + s.sha.slice(0, 8), () => {
      const r = checkMessage(body);
      ok(r.ok, "误判红：缺 " + r.missing.join("/") + " len=" + r.len);
    });
  }
  // C：逐段移除四段标题 → 精确判红且指名缺哪段；还原 → 判绿
  const goodKey = fixture.goodSamples[1].repo;
  const goodBody = gitLogBody(fixture.goodSamples[1].sha, goodKey);
  const mut = [
    ["改动清单", "【改动清单", "[改动清单"],
    ["行为差异", "【行为差异", "[行为差异"],
    ["验证证据", "【验证证据", "[验证证据"],
    ["未验证",   "【未验证",   "[未验证"],
  ];
  for (const [label, from, to] of mut) {
    t("C 移除「" + label + "」判红并指名", () => {
      const r = checkMessage(goodBody.replace(from, to));
      ok(!r.ok, "整段删了却仍判绿");
      ok(r.missing.includes(label), "没指名缺「" + label + "」，实际缺 " + r.missing.join("/"));
    });
  }
  t("C 还原后判绿", () => ok(checkMessage(goodBody).ok, "还原了却仍判红"));
  // D：规范本体被掏空 → 判红；还原 → 判绿
  t("C 规范挖空判红", () => {
    const r = specOk(spec.replace(/变更四问/g, "  "));
    ok(!r.ok, "挖掉核心锚点却仍判绿");
  });
  t("C 规范含 CRLF 判红", () => ok(!specOk(spec + String.fromCharCode(13)).ok, "混入 CRLF 却仍判绿"));
  t("C 规范原样判绿", () => ok(specOk(spec).ok, "原样却判红：" + JSON.stringify(specOk(spec))));
  // E：fixture 自身完整
  t("E fixture 四个仓基线齐全", () => {
    ok(fixture.schema === 1, "schema 不对");
    ok(Object.keys(fixture.repos).length === 4, "仓基线数不对");
    ok(fixture.thinSamples.length >= 3 && fixture.goodSamples.length >= 2, "样本数不对");
  });
} else {
  // 全量检查
  t("规范本体存在且未掏空（全 LF）", () => {
    ok(fs.existsSync(SPEC), "找不到 " + SPEC);
    const r = specOk(spec);
    ok(r.ok, "规范被掏空：" + (r.missing || ""));
  });
  t("基线 fixture 可解析", () => {
    ok(fixture.schema === 1, "schema 不对");
    ok(Object.keys(fixture.repos).length === 4, "仓基线数不对");
  });
  for (const [key, base] of Object.entries(fixture.repos)) {
    let bodies = [];
    t("扫描新提交 " + key, () => {
      bodies = newCommitBodies(key, base);
      ok(Array.isArray(bodies), "扫描结果不是数组");
    });
    for (let i = 0; i < bodies.length; i++) {
      t("新提交 " + key + " #" + (i + 1) + " 四段契约", () => {
        const r = checkMessage(bodies[i]);
        ok(r.ok, "缺段 " + (r.missing.join("/") || "无") +
          (r.thin ? "；正文过短 " + r.len + " 字（< " + MIN_LEN + "）" : "") +
          "；摘要「" + bodies[i].slice(0, 60).replace(/\n/g, " ") + "」");
      });
    }
  }
}

console.log("\n════ 变更契约门禁 · " + (process.argv.includes("--self-test") ? "SELF-TEST" : "FULL") +
  " · " + pass + " 通过 / " + fails.length + " 失败 ════");
if (fails.length) {
  console.log("失败项：\n  - " + fails.join("\n  - "));
  process.exit(1);
}
