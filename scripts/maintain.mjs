#!/usr/bin/env node
/**
 * 星集控仓库维护 CLI（2026-11-26）
 *
 * 用途：一条命令看清「版本 / 渠道 / 门禁 / 工作区 / 重复文件 / 线上 OTA」，
 * 只读，不发版、不改文件、不重启服务。
 *
 * 用法：
 *   node scripts/maintain.mjs                 # 默认体检（版本+渠道+关键门禁+工作区）
 *   node scripts/maintain.mjs --gates         # 只跑关键门禁（版本真源 / main 行数 / 文件规模 / 文案）
 *   node scripts/maintain.mjs --full-gates    # 跑 shared-qml 全部 test-*.mjs + main 行数
 *   node scripts/maintain.mjs --duplicates    # 额外统计源码重复组
 *   node scripts/maintain.mjs --online        # 额外查本机 8788 与公网 beta/stable
 *   node scripts/maintain.mjs --json          # 机器可读（CI/后续工具用）
 *
 * 退出码：0 全部通过；1 有门禁红（--gates/--full-gates 时）；2 运行错误。
 */
import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import { execFileSync } from 'node:child_process';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { readCanonical, readAll } from './version.mjs';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const CONTROL = path.join(ROOT, 'Stelarith-control-qt');
const VIEWER = path.join(ROOT, 'Stelarith-viewer-qt');
const CLOUD = path.join(ROOT, 'Stelarith-cloud');
const SHARED = path.join(ROOT, 'Stelarith-shared-qml');

const args = new Set(process.argv.slice(2));
const JSON_OUT = args.has('--json');
const DO_GATES = args.has('--gates') || args.has('--full-gates');
const FULL_GATES = args.has('--full-gates');
const DO_DUP = args.has('--duplicates');
const DO_ONLINE = args.has('--online');

function read(p) { return fs.readFileSync(p, 'utf8'); }
function readJson(p) { try { return JSON.parse(read(p)); } catch { return null; } }
function oneLine(s) { return String(s || '').replace(/\s+/g, ' ').trim(); }

function gitDirty(repo) {
  try {
    const out = execFileSync('git', ['-C', repo, 'status', '--porcelain'], { encoding: 'utf8' });
    return out.split(/\r?\n/).filter(Boolean).length;
  } catch { return -1; }
}

function versions() {
  const global = readCanonical();
  const byFile = Object.fromEntries(readAll().map((r) => [r.file, r.value]));
  const stable = readJson(path.join(CLOUD, 'ota.json'))?.products?.agent?.version || '?';
  const beta = readJson(path.join(CLOUD, 'ota-beta.json'))?.products?.agent?.version || '?';
  return {
    global,
    controlCmake: byFile['Stelarith-control-qt/CMakeLists.txt'] || '?',
    controlMain: byFile['Stelarith-control-qt/src/main.cpp'] || '?',
    viewerCmake: byFile['Stelarith-viewer-qt/CMakeLists.txt'] || '?',
    viewerMain: byFile['Stelarith-viewer-qt/src/main.cpp'] || '?',
    cloudPackage: byFile['Stelarith-cloud/package.json'] || '?',
    cloudStable: stable,
    cloudBeta: beta,
  };
}

async function channelStatus() {
  process.env.CLOUD_OTA_MANIFEST_FILE = path.join(CLOUD, 'ota.json');
  const ota = await import(pathToFileURL(path.join(CLOUD, 'src/ota.js')).href);
  const out = {};
  for (const ch of ['alpha', 'beta', 'stable']) {
    const e = ota.latestFor('agent', ch);
    out[ch] = e ? { version: e.version, channel: e.channel, url: e.url, publishedAt: e.publishedAt } : null;
  }
  const reg = readJson(path.join(CLOUD, 'ota-builds.json'));
  const builds = Object.values(reg?.builds || {}).filter((b) => b && b.product === 'agent');
  builds.sort((a, b) => Date.parse(b.publishedAt) - Date.parse(a.publishedAt));
  const latest = builds[0];
  return { effective: out, latestBuild: latest ? { version: latest.version, manualTiers: latest.manualTiers || [], publishedAt: latest.publishedAt } : null };
}

function runNode(script) {
  try {
    const out = execFileSync('node', [script], { cwd: ROOT, encoding: 'utf8', timeout: 120000 });
    return { ok: true, tail: out.split(/\r?\n/).filter(Boolean).slice(-4).join('\n') };
  } catch (e) {
    const tail = String(e.stdout || '').split(/\r?\n/).filter(Boolean).slice(-6).join('\n');
    return { ok: false, tail: tail || oneLine(e.message) };
  }
}

function keyGates() {
  const rows = [
    ['版本真源 VERSION', 'scripts/test-version-naming.mjs'],
    ['main.cpp 行数', 'Stelarith-control-qt/scripts/check-main-size.mjs'],
    ['文件规模 / 上帝类', 'Stelarith-shared-qml/scripts/test-file-size.mjs'],
    ['文案门禁', 'Stelarith-shared-qml/scripts/test-ui-terms.mjs'],
  ];
  return rows.map(([name, script]) => ({ name, ...runNode(script) }));
}

function fullGates() {
  const dir = path.join(SHARED, 'scripts');
  const tests = fs.readdirSync(dir)
    .filter((n) => /^test-.*\.mjs$/.test(n))
    .sort()
    .map((n) => ({ name: `shared/${n}`, ...runNode(path.join('Stelarith-shared-qml/scripts', n)) }));
  return [...keyGates(), ...tests];
}

const SRC_DIRS = [
  path.join(CONTROL, 'src'),
  path.join(CONTROL, 'qml'),
  path.join(VIEWER, 'src'),
  path.join(VIEWER, 'qml'),
  path.join(CLOUD, 'src'),
  path.join(SHARED, 'island'),
  path.join(SHARED, 'ui'),
  path.join(SHARED, 'arc'),
];
const SKIP = /(^|[\\/])(build|dist|vendor|node_modules|\.git)([\\/]|$)/i;

function duplicates() {
  const byHash = new Map();
  function walk(dir) {
    if (!fs.existsSync(dir)) return;
    for (const e of fs.readdirSync(dir, { withFileTypes: true })) {
      const p = path.join(dir, e.name);
      if (SKIP.test(p)) continue;
      if (e.isDirectory()) walk(p);
      else if (/\.(cpp|h|qml|js|mjs|ts|json|md)$/i.test(e.name)) {
        const h = crypto.createHash('sha256').update(fs.readFileSync(p)).digest('hex');
        if (!byHash.has(h)) byHash.set(h, []);
        byHash.get(h).push(path.relative(ROOT, p));
      }
    }
  }
  SRC_DIRS.forEach(walk);
  const groups = [...byHash.values()].filter((g) => g.length > 1);
  groups.sort((a, b) => b.length - a.length);
  return { groups: groups.length, files: groups.reduce((n, g) => n + g.length, 0), top: groups.slice(0, 5) };
}

function envToken() {
  const p = path.join(CLOUD, '.env');
  if (!fs.existsSync(p)) return '';
  const m = read(p).match(/^CLOUD_VIEWER_TOKEN=(.+)$/m);
  return m ? m[1].trim() : '';
}

async function online() {
  const token = envToken();
  const rows = [];
  for (const ch of ['beta', 'stable']) {
    try {
      const r = await fetch(`http://127.0.0.1:8788/api/ota/latest?product=agent&channel=${ch}`, {
        headers: token ? { Authorization: `Bearer ${token}` } : {},
        signal: AbortSignal.timeout(8000),
      });
      const j = await r.json();
      rows.push({ target: `local:${ch}`, ok: r.ok, version: j?.latest?.version || null, http: r.status });
    } catch (e) { rows.push({ target: `local:${ch}`, ok: false, error: oneLine(e.message) }); }
  }
  try {
    const r = await fetch('https://control.245959623.xyz/api/public/ota?product=agent&channel=beta', { signal: AbortSignal.timeout(10000) });
    const j = await r.json();
    rows.push({ target: 'public:beta', ok: r.ok, version: j?.latest?.version || null, http: r.status });
  } catch (e) { rows.push({ target: 'public:beta', ok: false, error: oneLine(e.message) }); }
  return rows;
}

async function main() {
  const out = {
    root: ROOT,
    versions: versions(),
    channels: await channelStatus(),
    dirty: { control: gitDirty(CONTROL), viewer: gitDirty(VIEWER), cloud: gitDirty(CLOUD), root: gitDirty(ROOT) },
  };
  if (DO_GATES) out.gates = FULL_GATES ? fullGates() : keyGates();
  if (DO_DUP) out.duplicates = duplicates();
  if (DO_ONLINE) out.online = await online();

  if (JSON_OUT) {
    console.log(JSON.stringify(out, null, 2));
  } else {
    console.log(`星集控维护体检 · ${new Date().toLocaleString('zh-CN')}`);
    console.log(`\n版本`);
    console.log(`  全局 VERSION ${out.versions.global}  （control/viewer/cloud 同号）`);
    console.log(`  control  CMake ${out.versions.controlCmake} / main ${out.versions.controlMain}`);
    console.log(`  viewer   CMake ${out.versions.viewerCmake} / main ${out.versions.viewerMain}`);
    console.log(`  cloud    package ${out.versions.cloudPackage} / OTA stable ${out.versions.cloudStable} / beta ${out.versions.cloudBeta}`);
    console.log(`\n渠道生效`);
    for (const ch of ['alpha', 'beta', 'stable']) {
      const e = out.channels.effective[ch];
      console.log(`  ${ch.padEnd(6)} ${e ? `${e.version}  ${e.channel}` : 'null'}`);
    }
    if (out.channels.latestBuild) {
      console.log(`  最新构建 ${out.channels.latestBuild.version} 设置=${JSON.stringify(out.channels.latestBuild.manualTiers)}`);
    }
    console.log(`\n工作区未提交`);
    console.log(`  control ${out.dirty.control} / viewer ${out.dirty.viewer} / cloud ${out.dirty.cloud} / root ${out.dirty.root}`);
    if (out.gates) {
      console.log(`\n门禁`);
      for (const g of out.gates) {
        const why = g.ok ? '' : ` — ${g.tail.split(/\r?\n/).filter(Boolean).pop() || ''}`;
        console.log(`  ${g.ok ? 'PASS' : 'FAIL'}  ${g.name}${why}`);
      }
    }
    if (out.duplicates) {
      console.log(`\n源码重复`);
      console.log(`  ${out.duplicates.groups} 组 / ${out.duplicates.files} 个文件`);
      for (const g of out.duplicates.top) console.log(`  ${g.length}×  ${g.slice(0, 3).join('  ')}`);
    }
    if (out.online) {
      console.log(`\n线上 OTA`);
      for (const r of out.online) console.log(`  ${r.ok ? 'OK' : 'ERR'}  ${r.target}  ${r.version || r.error || ''}`);
    }
  }

  if (DO_GATES && out.gates.some((g) => !g.ok)) process.exitCode = 1;
}

main().catch((e) => { console.error(`[maintain] ${e.stack || e}`); process.exit(2); });
