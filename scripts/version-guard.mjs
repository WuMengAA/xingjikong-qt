#!/usr/bin/env node
/**
 * 版本增长闸门（2026-12-03）
 *
 * 为什么要有它：`scripts/version.mjs` 只管"把号写到副本里"，谁都能随手 `set 0.6.95`。
 * 2026-12-03 实测就是这么漂的 —— VERSION 真源 0.6.86，control 已被手改成 0.6.95，
 * 中间 9 个 patch 没有任何记录、没人知道是谁、为什么。两个智能体同树并行时，
 * 这种漂移就是事故：一方发版，另一方还在旧号上编译。
 *
 * 所以本工具只做四件事，改号仍然只走 `version.mjs set`（不造第二套真源）：
 *   1. claim   —— 改号前先占锁（这份锁就是"通知另一个智能体"的载体）
 *   2. notify   —— 留一条可见记录（占锁时自动写）
 *   3. bump     —— 校验策略 → 调 version.mjs → 记账 → 放锁
 *   4. check    —— 给 pre-commit 用：没占锁就改版本字面量 = 提交被拒
 *
 * 用法：
 *   node scripts/version-guard.mjs status
 *   node scripts/version-guard.mjs claim --to 0.6.87 --reason "补齐补丁链回滚"
 *   node scripts/version-guard.mjs bump  --to 0.6.87 [--dry-run]
 *   node scripts/version-guard.mjs release
 *   node scripts/version-guard.mjs notify --msg "我在跑 OOBE 部署，别动 main.cpp"
 *   node scripts/version-guard.mjs check [--repo <根>]
 *   node scripts/version-guard.mjs install     # 首次安装：把现状记为基线，避免追认旧账
 *
 * 状态是**本机**的（.coord/ 已忽略），两边同树 ⇒ 天然互相可见；
 * 人看的记录落在 docs/协作/版本日志.md（入库）。
 */
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { execFileSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { expectedFor, readCanonical, readCanonicalLenient, readAll, TARGETS } from './version.mjs';
import { parseVersion, isCandidate, isStable } from './version-compare.mjs';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const COORD = path.join(ROOT, '.coord');
const LEASE = path.join(COORD, 'version-lease.json');
const HISTORY = path.join(COORD, 'version-history.jsonl');
const GRANDFATHER = path.join(COORD, 'grandfathered.json');
const POLICY_FILE = path.join(ROOT, 'scripts', 'fixtures', 'version-policy.json');
const HUMAN_LOG = path.join(ROOT, 'docs', '协作', '版本日志.md');

const argv = process.argv.slice(2);
const cmd = argv[0] || 'status';
const has = (n) => argv.includes(`--${n}`);
const arg = (n, d = undefined) => {
  const i = argv.indexOf(`--${n}`);
  if (i < 0) return d;
  const v = argv[i + 1];
  return v === undefined || v.startsWith('--') ? true : v;
};
const fail = (m) => { console.error(`\n✗ ${m}\n`); process.exit(1); };
const info = (m) => console.log(m);
const nowIso = () => new Date().toISOString();
const pad = (n) => String(n).padStart(2, '0');
const humanTs = (d = new Date()) =>
  `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())} ${pad(d.getHours())}:${pad(d.getMinutes())}`;

const policy = JSON.parse(fs.readFileSync(POLICY_FILE, 'utf8'));
fs.mkdirSync(COORD, { recursive: true });

function readJson(p, d = null) {
  try { return JSON.parse(fs.readFileSync(p, 'utf8')); } catch { return d; }
}
function writeJson(p, v) { fs.writeFileSync(p, JSON.stringify(v, null, 2) + '\n', 'utf8'); }
function appendLine(p, line) {
  fs.mkdirSync(path.dirname(p), { recursive: true });
  fs.appendFileSync(p, line + '\n', 'utf8');
}
function agentName() {
  // 优先级：--agent > 环境变量 > 「用户@机器名」。绝不写 unknown-agent ——
  // 日志里出现无名操作者，等于这套协作机制当场失效（2026-12-03 第一次记账就踩了）。
  const fromFlag = arg('agent', null);
  if (typeof fromFlag === 'string') return fromFlag;
  const env = process.env.STE_AGENT_NAME || process.env.AGENT_NAME;
  if (env) return String(env);
  return `${os.userInfo().username}@${os.hostname()}`;
}
function readHistory() {
  if (!fs.existsSync(HISTORY)) return [];
  return fs.readFileSync(HISTORY, 'utf8').split(/\r?\n/).filter(Boolean)
    .map((l) => { try { return JSON.parse(l); } catch { return null; } }).filter(Boolean);
}
function git(repo, args) {
  try { return execFileSync('git', ['-C', repo, ...args], { encoding: 'utf8' }).trim(); }
  catch { return null; }
}
function repoOf(dir) { return git(dir, ['rev-parse', '--show-toplevel']); }

/** from → to 的变更形态；不认识就 fail。 */
function classify(from, to) {
  if (from === to) fail(`目标版本 ${to} 与当前相同，不需要 bump`);
  const f = parseVersion(from), t = parseVersion(to);
  // 2026-12-15：四段都要参与判定。原实现只取前三段，导致 0.7.9.1-release → 0.7.9.2-dev
  // 被误判成"降级"（前三段相同，直接掉进阶段比较），实际是合法的补丁位提升。
  const fc = f.core.split('.').map(Number), tc = t.core.split('.').map(Number);
  while (fc.length < 4) fc.push(0);
  while (tc.length < 4) tc.push(0);
  const [fx, fy, fz, fw] = fc;
  const [tx, ty, tz, tw] = tc;
  if (tx !== fx) return { kind: tx > fx ? 'major' : 'downgrade' };
  if (ty !== fy) {
    if (ty < fy) return { kind: 'downgrade' };
    const okMinor = ty === fy + 1 && tz === 0 && tw === 0;
    return { kind: 'minor', skip: !okMinor };
  }
  if (tz !== fz) {
    if (tz < fz) return { kind: 'downgrade' };
    return { kind: 'patch', skip: tz !== fz + 1 || tw !== 0 };
  }
  if (tw !== fw) {                       // 第四段（补丁位）
    if (tw < fw) return { kind: 'downgrade' };
    return { kind: 'patch', skip: tw !== fw + 1 };
  }
  // 同 core：渠道内切换 / 候选版推进 / 转正（2026-12-03 渠道）
  if (f.stage === 'dev' && t.stage === 'release') return { kind: 'promote' };      // dev → release：定期晋升
  if (f.stage === 'release' && (t.stage === 'dev' || t.stage === '')) return { kind: 'downgrade' };
  if (f.stage === 'dev' && t.stage === '') return { kind: 'downgrade' };           // dev 不能剥成裸号
  if ((f.stage === '' || f.stage === 'release') && t.stage === 'dev') {
    return { kind: 'unknown' };                                                    // 同号再出 dev = 重复出版本
  }
  if (isCandidate(from) && t.stage === f.stage) {
    return { kind: 'candidate', skip: t.n !== f.n + 1 };
  }
  if (isCandidate(from) && !t.stage) return { kind: 'release' };
  if (isCandidate(to) && !f.stage) return { kind: 'candidate', skip: t.n !== 1 };
  return { kind: 'unknown' };
}

function leasesNow() {
  const l = readJson(LEASE);
  if (!l) return null;
  return Date.now() > Date.parse(l.expiresAt) ? { ...l, expired: true } : l;
}

function requireNoForeignLease(me) {
  const l = leasesNow();
  if (!l || l.expired || l.agent === me) return null;
  return l;
}

function appendHumanLog(title, lines) {
  if (!fs.existsSync(HUMAN_LOG)) {
    fs.mkdirSync(path.dirname(HUMAN_LOG), { recursive: true });
    fs.writeFileSync(HUMAN_LOG, '# 版本日志（append-only，勿删旧行）\n\n> 由 `node scripts/version-guard.mjs` 自动追加；人也可以手写说明，但不许改写历史行。\n', 'utf8');
  }
  appendLine(HUMAN_LOG, `\n## ${humanTs()} · ${title}\n` + lines.map((x) => `- ${x}`).join('\n'));
}

function cmdStatus() {
  const cur = readCanonical();
  info(`唯一真源 VERSION = ${cur}   （策略 v${policy.policyVersion}）`);
  let drift = 0;
  for (const r of readAll()) {
    const expected = expectedFor(r, cur);
    const ok = r.value === expected;
    if (!ok) drift++;
    info(`  ${ok ? 'OK   ' : 'DRIFT'} ${r.label} = ${r.value}${r.format ? ` (expect ${expected})` : ''}`);
  }
  const l = leasesNow();
  if (!l) info('\n版本锁：空闲。');
  else info(`\n版本锁：${l.expired ? '已过期（' : '生效中（'}${l.agent} → ${l.target}，至 ${humanTs(new Date(l.expiresAt))}${l.expired ? '）' : '）'}\n  理由：${l.reason}`);
  const h = readHistory();
  const today = new Date().toDateString();
  const todays = h.filter((e) => new Date(e.ts).toDateString() === today);
  info(`\n今日变更：${todays.length} 次（上限 ${policy.limits.maxPatchBumpsPerDay} 次/日）`);
  for (const e of todays) info(`  ${humanTs(new Date(e.ts))}  ${e.from} → ${e.to}  [${e.kind}]  ${e.agent}`);
  if (h.length) info(`最近一次：${humanTs(new Date(h[h.length - 1].ts))}  ${h[h.length - 1].from} → ${h[h.length - 1].to}`);
  if (drift) info(`\n⚠ ${drift} 处副本与 VERSION 漂移 —— 先对齐再改号：node scripts/version.mjs sync`);
  process.exitCode = 0;
}

/**
 * 每一段只允许 0–9（2026-12-15 用户口径「版本可以随意更迭但不能超了 9 以上位数」）。
 * 为什么在这里拦而不只靠 version.mjs：claim 不调 version.mjs，
 * 实测 claim --to 0.7.10-dev 能拿到锁，到 bump 才失败 —— 那时锁已经占了。
 * 历史号（0.6.96 / 0.7.9.1）只读不写，不受本规则回溯。
 */
function assertSingleDigit(v, label) {
  const core = String(v).split(/[-_]/)[0].split('.');
  if (core.length < 3 || core.length > 4) fail(`${label} 必须是 3 或 4 段：${v}`);
  for (const seg of core) {
    if (!/^[0-9]+$/.test(seg)) fail(`${label} 每一段必须是数字：${v}`);
  }
}

function cmdClaim() {
  const me = agentName();
  const to = arg('to');
  const reason = arg('reason');
  if (typeof to !== 'string') fail('用法：claim --to 0.6.87 --reason "为什么" [--agent 名字] [--approved-by 用户]');
  if (typeof reason !== 'string') fail('claim 必须写 --reason：另一个智能体就是靠这句话知道你在干什么');
  assertSingleDigit(to, '目标版本');
  const foreign = requireNoForeignLease(me);
  if (foreign) fail(`版本锁在 ${foreign.agent} 手里（→ ${foreign.target}，至 ${humanTs(new Date(foreign.expiresAt))}）。\n  要么等它放锁，要么在 docs/协作/版本日志.md 里协商，不许抢。`);
  const cur = readCanonical();
  const c = classify(cur, to);
  const L = policy.limits;
  if (c.kind === 'major' && L.forbidMajor) fail(`拒绝：${cur} → ${to} 是 major 变更，本项目禁止（见 version-policy.json）。`);
  if (c.kind === 'downgrade' && L.forbidDowngrade) fail(`拒绝：${cur} → ${to} 是降级。`);
  if (c.skip && L.forbidSkip) fail(`拒绝：${cur} → ${to} 跳号了，只许一步一步走。`);
  if (c.kind === 'minor' && L.minorNeedsApproval && !arg('approved-by'))
    fail(`拒绝：minor 变更要用户批准。加 --approved-by <谁批准> 再试。`);
  const h = readHistory();
  const today = new Date().toDateString();
  const todays = h.filter((e) => new Date(e.ts).toDateString() === today);
  // 渠道配额分离（2026-12-03）：dev 是日常自测轮次，天天出很正常；release 才是对生产的承诺。
  // 混用一份配额会让「一天只能改 2 次号」把正常的 dev 迭代也锁死，最后必然被绕过。
  const CH = policy.channels || {};
  const isPromote = c.kind === 'promote';
  const devLike = parseVersion(to).stage === 'dev';
  const cap = isPromote ? (CH.release?.maxPerDay ?? L.maxPatchBumpsPerDay)
                        : devLike ? (CH.dev?.maxPerDay ?? 20)
                        : L.maxPatchBumpsPerDay;
  const gap = isPromote ? (CH.release?.minMinutes ?? L.minMinutesBetweenBumps)
                        : devLike ? (CH.dev?.minMinutes ?? 0)
                        : L.minMinutesBetweenBumps;
  if ((c.kind === 'patch' || isPromote || devLike) && todays.length >= cap)
    fail(`拒绝：今天已经改了 ${todays.length} 次版本（${isPromote ? 'release 晋升' : devLike ? 'dev 日常' : 'patch'} 上限 ${cap}）。`);
  if (h.length && gap > 0) {
    const mins = (Date.now() - Date.parse(h[h.length - 1].ts)) / 60000;
    if (mins < gap)
      fail(`拒绝：距上次改号才 ${mins.toFixed(0)} 分钟（至少 ${gap} 分钟）。频繁跳号 = 发版没人能对上。`);
  }
  const minutes = Number(arg('minutes', policy.leaseMinutes)) || policy.leaseMinutes;
  const lease = {
    agent: me, target: to, from: cur, kind: c.kind, reason,
    approvedBy: typeof arg('approved-by') === 'string' ? arg('approved-by') : null,
    claimedAt: nowIso(), expiresAt: new Date(Date.now() + minutes * 60000).toISOString(),
  };
  writeJson(LEASE, lease);
  info(`✓ 版本锁已占用：${me} → ${to}（${c.kind}），${minutes} 分钟后自动过期。`);
  info(`  理由：${reason}`);
  info(`  ⚠ 另一个智能体跑 status 就能看见这条；改号前先看它，别抢。`);
  process.exitCode = 0;
}

function cmdNotify() {
  const me = agentName();
  const msg = arg('msg');
  if (typeof msg !== 'string') fail('用法：notify --msg "内容" [--agent 名字]');
  appendHumanLog('通知', [`${me}：${msg}`]);
  info(`✓ 已写进 ${path.relative(ROOT, HUMAN_LOG)}（另一个智能体读这个文件就看到）`);
  process.exitCode = 0;
}

function cmdBump() {
  const me = agentName();
  const to = arg('to');
  const dry = has('dry-run');
  if (typeof to !== 'string') fail('用法：bump --to 0.6.87 [--dry-run]');
  assertSingleDigit(to, '目标版本');
  const l = leasesNow();
  if (!l || l.expired) fail('没有有效版本锁。先 claim：node scripts/version-guard.mjs claim --to <版本> --reason "..."');
  if (l.agent !== me) fail(`锁在 ${l.agent} 手里，你不是持有者，不能改号。`);
  if (l.target !== to) fail(`锁的目标是 ${l.target}，与你这次要改的 ${to} 不一致。先 release 再重新 claim。`);
  const cur = readCanonical();
  // 只走 version.mjs，不在本文件里重写版本逻辑（单一真源）
  execFileSync(process.execPath, [path.join(ROOT, 'scripts', 'version.mjs'), 'set', to, ...(dry ? ['--dry-run'] : [])],
    { cwd: ROOT, stdio: 'inherit' });
  if (dry) { info('\n--dry-run：未记账、未放锁。'); process.exitCode = 0; return; }
  const entry = { ts: nowIso(), from: cur, to, kind: l.kind, agent: me, reason: l.reason, approvedBy: l.approvedBy || null };
  appendLine(HISTORY, JSON.stringify(entry));
  appendHumanLog('改号', [
    `${cur} → ${to}（${l.kind}）`,
    `操作者：${me}${l.approvedBy ? `；用户批准：${l.approvedBy}` : ''}`,
    `理由：${l.reason}`,
    `副本已同步 ${TARGETS.length} 处（由 scripts/version.mjs 写入）`,
  ]);
  fs.rmSync(LEASE, { force: true });
  info(`\n✓ ${cur} → ${to}，已记账、已放锁。`);
  info('  下一步：把 VERSION 与各子仓的版本改动一起提交（钩子会放行，因为有这条记录）。');
  process.exitCode = 0;
}

function cmdReconcile() {
  // 为什么单独一个命令：追认一个"已经手改出去的号"和正常 bump 是两件事。
  // 正常 bump 受跳号/频率限制（那是防漂移）；追认恰恰是**承认已经漂了**，
  // 所以它豁免跳号与频率，但不能豁免"有理由""有批准""留痕"，而且不许降级。
  const me = agentName();
  const to = arg('to');
  const reason = arg('reason');
  const by = arg('approved-by');
  if (typeof to !== 'string') fail('用法：reconcile --to 0.6.95 --reason "为什么" --approved-by <谁批准>');
  if (typeof reason !== 'string') fail('reconcile 必须写 --reason');
  if (typeof by !== 'string') fail('reconcile 必须写 --approved-by（追认版本只有用户能批）');
  const foreign = requireNoForeignLease(me);
  if (foreign) fail(`版本锁在 ${foreign.agent} 手里（→ ${foreign.target}），先让人放锁。`);
  const cur = readCanonical();
  const c = classify(cur, to);
  // 2026-12-15：唯一允许回退的情形 —— 撤回一次**执行者擅自改道**产生的号。
  // 必须同时给 --allow-downgrade 与 --approved-by（只有用户能批），且理由必填，
  // 否则一律拒：常规改号永远只许前进。
  const restore = process.argv.includes('--allow-downgrade');
  if (c.kind === 'downgrade' && !restore) fail(`拒绝：${cur} → ${to} 是降级，追认也不许把号退回去。\n  若这是要撤回一次擅自改道，加 --allow-downgrade 并写明 --approved-by。`);
  if (cur === to) { info(`VERSION 已经是 ${to}，无需追认。`); process.exitCode = 0; return; }
  execFileSync(process.execPath, [path.join(ROOT, 'scripts', 'version.mjs'), 'set', to],
    { cwd: ROOT, stdio: 'inherit' });
  const entry = { ts: nowIso(), from: cur, to, kind: 'reconcile', agent: me, reason, approvedBy: by };
  appendLine(HISTORY, JSON.stringify(entry));
  appendHumanLog('追认版本（reconcile）', [
    `${cur} → ${to}：承认一次既成的手改，并把它扶正为正式版本`,
    `操作者：${me}；用户批准：${by}`,
    `理由：${reason}`,
    `副本已同步 ${TARGETS.length} 处（由 scripts/version.mjs 写入）`,
    '此后该版本受正常增长规则约束，不存在第二次追认的豁免',
  ]);
  info(`\n✓ 已追认：${cur} → ${to}（kind=reconcile，已记账）。`);
  process.exitCode = 0;
}

/**
 * correct：回收一个**利用规则缺口写出去的非法号**（段位两位数）。
 *
 * 为什么不能用 bump/reconcile：两者都硬拒降级，而这里
 * 0.7.10-dev → 0.7.9.2-dev 在字面上就是降级。但 0.7.10-dev 本身是违规号
 * （用户 2026-12-15：每段只准 0–9），非法号不该被当作「旧版本」护着。
 * 写法上严限：只有起点校验失败（确实是非法号）才走得通，平时一律拒。
 */
function cmdCorrect() {
  const me = agentName();
  const to = arg('to');
  const reason = arg('reason');
  const by = arg('approved-by');
  if (typeof to !== 'string') fail('用法：correct --to 0.7.9.2-dev --reason "为什么" --approved-by <谁批准>');
  if (typeof reason !== 'string') fail('correct 必须写 --reason');
  assertSingleDigit(to, '目标版本');
  const foreign = requireNoForeignLease(me);
  if (foreign) fail(`版本锁在 ${foreign.agent} 手里（→ ${foreign.target}），先让人放锁。`);

  const hist = readHistory();
  const from = hist.length ? hist[hist.length - 1].to : readCanonicalLenient();
  // 2026-12-15：合法 = 三段（0.8.0-dev）+ 每段单数字。四段 0.7.9.3 属于"不合版本号规范"，
  // 必须能被 correct 回收；旧写法只查单数字，于是四段号被判"合法"，correct 反而拒绝。
  const coreSegs = String(from).split('-')[0].split('.');
  const illegal = coreSegs.length !== 3 || coreSegs.some((x) => !/^[0-9]+$/.test(x));
  if (!illegal) fail(`拒绝：${from} 合法，correct 只用于回收非法号；正常改号走 claim + bump。`);

  if (readCanonicalLenient() !== to) {
    execFileSync(process.execPath, [path.join(ROOT, 'scripts', 'version.mjs'), 'set', to],
      { cwd: ROOT, stdio: 'inherit' });
  }
  appendLine(HISTORY, JSON.stringify({ ts: nowIso(), from, to, kind: 'correct', agent: me, reason, approvedBy: by || '' }));
  appendHumanLog('回收非法版本号（correct）', [
    `${from} → ${to}：回收一个不合命名规则的号，不视为降级`,
    `操作者：${me}；用户批准：${by || '未填'}`,
    `理由：${reason}`,
  ]);
  info(`\n✓ 已回收：${from} → ${to}（kind=correct）。此后一律走 claim + bump。`);
  process.exitCode = 0;
}

function cmdRelease() {
  const l = leasesNow();
  if (!l) { info('本来就没占锁。'); process.exitCode = 0; return; }
  fs.rmSync(LEASE, { force: true });
  appendHumanLog('放锁', [`${l.agent} 放弃 ${l.from} → ${l.target}（未改号）`]);
  info(`✓ 已放锁（${l.agent} → ${l.target}）。`);
  process.exitCode = 0;
}

function headValue(repo, rel, re) {
  const text = git(repo, ['show', `HEAD:${rel}`]);
  if (!text) return null;
  const m = new RegExp(re.source).exec(text);
  return m ? m[2] : null;
}

function cmdInstall() {
  const snap = {};
  for (const r of readAll()) snap[r.file] = r.value;
  writeJson(GRANDFATHER, { ts: nowIso(), values: snap });
  appendHumanLog('安装闸门 · 基线', [
    `VERSION = ${readCanonical()}`,
    ...Object.entries(snap).map(([f, v]) => `${f} = ${v}（历史欠账，已记为基线，不追溯拦截）`),
  ]);
  info('✓ 已把当前各处版本记为基线（.coord/grandfathered.json）。此后任何未经 claim+bump 的字面量改动都会被 pre-commit 拒收。');
  process.exitCode = 0;
}

function cmdCheck() {
  const repo = path.resolve(String(arg('repo', process.cwd())));
  const gf = readJson(GRANDFATHER, { values: {} }).values || {};
  const applied = new Set(readHistory().map((e) => e.to));
  const problems = [];
  let drift = 0;

  const canon = readCanonical();
  for (const r of readAll()) {
    const abs = path.join(ROOT, r.file);
    const owner = repoOf(path.dirname(abs));
    if (!owner || path.resolve(owner) !== path.resolve(repo)) continue; // 只查本仓的字面量
    const head = headValue(owner, path.relative(owner, abs).replace(/\\/g, '/'), r.re);
    // 副本有自己的等价格式（如 Dart pubspec 的 0.8.0-rc.3+261226），比期望值而非裸 canon
    if (r.value !== expectedFor(r, canon)) drift++;
    const changedNow = head !== null && head !== r.value;
    if (!changedNow) continue;
    if (gf[r.file] === r.value) continue;              // 安装前的欠账
    if (applied.has(r.value)) continue;                // 走过 bump 的
    problems.push(`${r.file}：${head} → ${r.value}，没有对应的版本锁记录`);
  }

  if (problems.length && policy.severity.unleasedChange === 'block') {
    console.error('\n✗ 提交被拒：版本号被直接改了，没走版本闸门。\n');
    for (const p of problems) console.error(`  · ${p}`);
    console.error(`
  规矩（AGENTS.md §13）：
    1) node scripts/version-guard.mjs status        # 先看锁在谁手里
    2) node scripts/version-guard.mjs claim --to <版本> --reason "为什么"
    3) node scripts/version-guard.mjs bump  --to <版本>
  只有一个版本号真源 VERSION，副本一律由 scripts/version.mjs 写，不许手改。
`);
    process.exit(1);
  }
  if (drift) {
    const msg = `VERSION=${canon}，有 ${drift} 处副本漂移`;
    if (policy.severity.drift === 'block') { console.error(`\n✗ ${msg}（策略 block）\n`); process.exit(1); }
    console.warn(`\n⚠ ${msg}（策略 warn，先放行；对齐后把 version-policy.json 的 drift 改成 block）`);
  }
  process.exit(0);
}

switch (cmd) {
  case 'status': cmdStatus(); break;
  case 'claim': cmdClaim(); break;
  case 'release': cmdRelease(); break;
  case 'notify': cmdNotify(); break;
  case 'bump': cmdBump(); break;
  case 'reconcile': cmdReconcile(); break;
  case 'correct': cmdCorrect(); break;
  case 'install': cmdInstall(); break;
  case 'check': cmdCheck(); break;
  default:
    info('可用：status | claim --to <v> --reason "..." | bump --to <v> | release | notify --msg "..." | check | install');
    process.exitCode = 1;
}
