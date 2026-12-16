#!/usr/bin/env node
/**
 * 星集控全局版本号工具（预设 U1：单轨版本，2026-11-26）
 *
 * 唯一真源：仓库根 `VERSION`（一行 X.Y.Z，可带 -alpha.N / -rc.N）。
 * 其余副本都是**生成物**，由本工具写入，不手改：
 *   control CMakeLists AGENT_VERSION
 *   control src/main.cpp kAppVersion
 *   viewer  CMakeLists VIEWER_VERSION
 *   viewer  src/main.cpp kViewerVersion
 *   cloud   package.json version
 *   cloud   package-lock.json version（顶层 + packages[""]，两处）
 *
 * 用法：
 *   node scripts/version.mjs show       # 查看全部副本，漂移即红
 *   node scripts/version.mjs check      # CI/门禁用；漂移退出 1
 *   node scripts/version.mjs sync       # 把 VERSION 写到全部副本
 *   node scripts/version.mjs set 0.6.77 [--dry-run]
 *   node scripts/version.mjs bump [--stage rc|alpha] [--dry-run]
 *   node scripts/version.mjs release [--dry-run]
 *
 * 发版默认 beta、stable 需人工确认的规则仍由云端 release-policy 管；本工具只改号，不发布。
 */
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { parseVersion, isCandidate, isStable } from './version-compare.mjs';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const VERSION_FILE = path.join(ROOT, 'VERSION');
// 2026-12-03 渠道后缀：X.Y.Z-dev（日常自测）/ X.Y.Z-release（生产发行）；仍兼容 alpha.N / rc.N 与裸号。
// 2026-12-15 用户口径「版本可以随意更迭但不能超了 9 以上位数」：每一段只允许 0–9，
// 到 9 再 +1 就往前进位（0.7.9.9 → 0.8.0.0），不会出现 0.7.10 这种两位段。
// 2026-12-15：版本号回到 SemVer 三段 MAJOR.MINOR.PATCH（可带 -rc.N / -dev / -release）。
// 四段 0.7.9.3 既不是 SemVer 也不是国内惯例，用户已点名作废；每段仍只允许 0–9 单数字。
// 四段体系（用户 2026-12-14 手写笔记）：大版.中版.小版.补丁；每段只许 0–9。
// 三段形式保留合法（历史号与三段客户端仍要能比、能装），但新号一律四位。
const NAMING_RE = /^\d+(?:\.\d+){2,3}(?:-(?:(?:alpha|rc)\.[1-9]\d*|dev|release))?$/;

/** 版本副本：每条必须恰好匹配 1 次；多一处/少一处都说明结构变了。 */
const TARGETS = [
  {
    label: 'control/CMakeLists.txt AGENT_VERSION',
    file: 'Stelarith-control-qt/CMakeLists.txt',
    re: /(set\(AGENT_VERSION[ \t]+")([^"]*)("\))/,
  },
  {
    label: 'control/src/main.cpp    kAppVersion',
    file: 'Stelarith-control-qt/src/main.cpp',
    re: /(kAppVersion[ \t]*=[ \t]*")([^"]*)(")/,
  },
  {
    label: 'viewer/CMakeLists.txt  VIEWER_VERSION',
    file: 'Stelarith-viewer-qt/CMakeLists.txt',
    re: /(set\(VIEWER_VERSION[ \t]+")([^"]*)("\))/,
  },
  {
    label: 'viewer/src/main.cpp     kViewerVersion',
    file: 'Stelarith-viewer-qt/src/main.cpp',
    re: /(kViewerVersion[ \t]*=[ \t]*")([^"]*)(")/,
  },
  {
    label: 'cloud/package.json      version',
    file: 'Stelarith-cloud/package.json',
    re: /("version"[ \t]*:[ \t]*")([^"]*)(")/,
  },
  {
    label: 'cloud/package-lock.json version×2',
    file: 'Stelarith-cloud/package-lock.json',
    // 只匹配顶层与 packages[""] 的自名版本；不能误改 node_modules/ws 的 8.22.0
    re: /("name"[ \t]*:[ \t]*"stelarith-cloud-ws"[ \t]*,[ \t]*\r?\n[ \t]*"version"[ \t]*:[ \t]*")([^"]*)(")/,
    multi: true,
  },
];

const argv = process.argv.slice(2);
const cmd = argv[0] || 'show';
const has = (n) => argv.includes(`--${n}`);
const dry = has('dry-run');
function arg(n, def = undefined) {
  const i = argv.indexOf(`--${n}`);
  if (i < 0) return def;
  const v = argv[i + 1];
  return v === undefined || v.startsWith('--') ? true : v;
}
function fail(m) { console.error(`\n✗ ${m}\n`); process.exit(1); }
function log(m) { console.log(m); }

function readCanonical() {
  if (!fs.existsSync(VERSION_FILE)) fail(`缺少 ${VERSION_FILE}`);
  const v = fs.readFileSync(VERSION_FILE, 'utf8').trim();
  if (!NAMING_RE.test(v)) fail(`VERSION 里的 ${v} 不合命名规范（X.Y.Z / -alpha.N / -rc.N）`);
  return v;
}

// 2026-12-15：回收非法号（如四段 0.7.9.3）时要先读得出这个非法值，
// 不能被 readCanonical 的命名校验先拦下来——否则 correct 永远跑不通。
export function readCanonicalLenient() {
  if (!fs.existsSync(VERSION_FILE)) fail(`缺少 ${VERSION_FILE}`);
  return fs.readFileSync(VERSION_FILE, 'utf8').trim();
}

function readOne(t) {
  const abs = path.join(ROOT, t.file);
  if (!fs.existsSync(abs)) fail(`找不到 ${t.file}`);
  const text = fs.readFileSync(abs, 'utf8');
  const g = new RegExp(t.re.source, 'g');
  const hits = text.match(g) || [];
  if (t.multi) {
    if (!hits.length) fail(`${t.file} 没匹配到「${t.label}」`);
    const values = hits.map((h) => t.re.exec(h)[2]);
    if (new Set(values).size !== 1) fail(`${t.file} 内部版本不一致：${values.join(' / ')}`);
    return { ...t, abs, text, value: values[0], values };
  }
  if (hits.length !== 1) fail(`${t.file} 的「${t.label}」匹配到 ${hits.length} 处（应为 1 处），先别改`);
  const m = t.re.exec(text);
  return { ...t, abs, text, value: m[2], values: [m[2]] };
}

function readAll() { return TARGETS.map(readOne); }

function writeAll(newVer, dryRun = dry) {
  if (!NAMING_RE.test(newVer)) fail(`版本 ${newVer} 不合命名规范`);
  const planned = readAll().map((r) => {
    const g = new RegExp(r.re.source, 'g');
    const text = r.multi ? r.text.replace(g, `$1${newVer}$3`) : r.text.replace(r.re, `$1${newVer}$3`);
    if (text === r.text && !r.values.every((v) => v === newVer)) fail(`${r.file} 替换后内容未变，锚点失效`);
    return { ...r, text };
  });
  for (const p of planned) {
    const g = new RegExp(p.re.source, 'g');
    const values = (p.text.match(g) || []).map((h) => p.re.exec(h)[2]);
    if (!values.length || values.some((v) => v !== newVer)) fail(`${p.file} 回读不符（${values.join(' / ') || '无匹配'}）`);
  }
  if (dryRun) {
    log('\n--dry-run：不写文件。');
    for (const p of planned) log(`  would update ${p.file}`);
    return;
  }
  fs.writeFileSync(VERSION_FILE, `${newVer}\n`, 'utf8');
  for (const p of planned) fs.writeFileSync(p.abs, Buffer.from(p.text, 'utf8'));
}

function cmdShow() {
  const canonical = readCanonical();
  log(`唯一真源 VERSION = ${canonical}`);
  let drift = 0;
  for (const r of readAll()) {
    const ok = r.value === canonical;
    if (!ok) drift++;
    log(`  ${ok ? 'OK  ' : 'DRIFT'} ${r.label} = ${r.value}`);
  }
  log(drift ? `\n✗ ${drift} 处副本与 VERSION 漂移；跑 node scripts/version.mjs sync` : '\n✓ 全部副本一致');
  return drift === 0;
}

/** 每段只能 0–9：在**最后一段**+1，遇 9 往前进位，一直进到第一段就要求人定大版。
 *  四段号（0.7.9.3）加一得 0.7.9.4，绝不补成三段把补丁位抹掉。 */
function carryAdd(core) {
  const parts = core.split('.').map((x) => parseInt(x, 10));
  for (let i = parts.length - 1; i >= 0; i--) {
    if (parts[i] < 9) { parts[i] += 1; for (let j = i + 1; j < parts.length; j++) parts[j] = 0; return parts; }
  }
  fail(`版本已顶到 ${core}，每段不允许超 9 —— 需要交由人定大版`);
}

function nextVersion(cur, { stage = null, release = false } = {}) {
  const { core, stage: st, n } = parseVersion(cur);
  const [X, Y, Z] = core.split('.').map((x) => parseInt(x, 10));
  if (release) {
    // 转正：dev → release（2026-12-03 渠道）；alpha/rc → 裸号（历史行为，保留）
    if (st === 'dev') return `${core}-release`;
    if (!isCandidate(cur)) fail(`${cur} 不是候选版，无需转正`);
    return core;
  }
  if (stage === 'dev' || stage === 'release') {
    // dev 永远开新号：同号再出一个 dev 没有意义（版本号必须单调增）
    if (stage === 'dev') return `${carryAdd(core).join('.')}-dev`;
    if (st === 'dev' || isCandidate(cur)) return `${core}-release`;
    fail(`只有同一核心的 dev/候选版能晋为 release（当前 ${cur}）`);
  }
  if (stage) {                                              // alpha / rc 旧逻辑
    if (stage === st) return `${core}-${stage}.${n + 1}`;
    return `${core}-${stage}.1`;
  }
  if (isCandidate(cur)) return `${core}-${st}.${n + 1}`;
  // 不带参数 = 「开下一轮开发版」：dev / release / 裸号 都 +1 patch 出新的 dev
  return `${carryAdd(core).join('.')}-dev`;
}

function main(args = argv) {
  const command = args[0] || 'show';
  const dryRun = args.includes('--dry-run');
  if (command === 'show') { process.exitCode = cmdShow() ? 0 : 1; return; }
  if (command === 'check') { process.exitCode = cmdShow() ? 0 : 1; return; }
  if (command === 'sync') {
    const canonical = readCanonical();
    writeAll(canonical, dryRun);
    log(dryRun ? `\n--dry-run：VERSION=${canonical}，未写副本` : `\n✓ 已把 VERSION=${canonical} 同步到 ${TARGETS.length} 处副本`);
    process.exitCode = 0;
    return;
  }
  if (command === 'set') {
    const v = (args.find((x, i) => i > 0 && !x.startsWith('--') && args[i - 1] !== '--to')) || arg('to', undefined);
    if (typeof v !== 'string' || !NAMING_RE.test(v)) fail('用法：node scripts/version.mjs set 0.6.77（版本须合命名规范）');
    writeAll(v, dryRun);
    log(dryRun ? `\n--dry-run：would set ${v}` : `\n✓ VERSION 与 ${TARGETS.length} 处副本已统一为 ${v}`);
    process.exitCode = 0;
    return;
  }
  if (command === 'bump') {
    const cur = readCanonical();
    const stage = typeof arg('stage', null) === 'string' ? arg('stage') : null;
    if (stage && !['rc', 'alpha', 'dev', 'release'].includes(stage))
      fail('--stage 只能是 dev / release（渠道）或 rc / alpha（旧阶段）');
    const next = nextVersion(cur, { stage });
    writeAll(next, dryRun);
    log(dryRun ? `\n--dry-run：${cur} → ${next}` : `\n✓ ${cur} → ${next}（VERSION + ${TARGETS.length} 处副本）`);
    process.exitCode = 0;
    return;
  }
  if (command === 'release') {
    const cur = readCanonical();
    const next = nextVersion(cur, { release: true });
    writeAll(next, dryRun);
    log(dryRun ? `\n--dry-run：${cur} → ${next}` : `\n✓ ${cur} → ${next}（已转正）`);
    process.exitCode = 0;
    return;
  }
  log(`未知命令：${command}`);
  log('可用：show | check | sync | set <版本> | bump [--stage dev|release|rc|alpha] | release   （都可加 --dry-run）');
  process.exitCode = 1;
}

export { ROOT, VERSION_FILE, TARGETS, readCanonical, readAll, writeAll, main };
if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) main();
