#!/usr/bin/env node
// 星集控 · 项目 wiki 生成器（2026-12-15 · 用户点单「为什么没有一个供人和 ai 看的文档 wiki」）
//
// 为什么是生成的：此前 docs/developer-wiki/index.html 是手写的 107KB 单文件，
// 一周就写歪（还在说 qml/shell、四段号当三段），根目录也没有入口 ⇒ 等于没有。
// 凡是"从代码就能问出来"的事实（版本、模块、门禁、债、最近提交）一律自动采，
// 人手只维护 docs/wiki/facts.json（端口/域名/角色这类代码里没有的常识）。
//
// 用法：
//   node scripts/gen-wiki.mjs            # 写 docs/wiki/index.md + index.html
//   node scripts/gen-wiki.mjs --check    # 只比对是否过期（CI/提交前用，不写盘）
import fs from 'node:fs';
import path from 'node:path';
import { execFileSync } from 'node:child_process';

const ROOT = path.resolve(path.dirname(new URL(import.meta.url).pathname.replace(/^\/([A-Za-z]:)/, '$1')), '..');
const OUT = path.join(ROOT, 'docs', 'wiki');
const FACTS = path.join(OUT, 'facts.json');
const CHECK = process.argv.includes('--check');

const read = (p, d = '') => { try { return fs.readFileSync(p, 'utf8'); } catch { return d; } };
const git = (repo, args) => {
  try {
    return execFileSync('git', ['-C', path.join(ROOT, repo), ...args], { encoding: 'utf8' }).trim();
  } catch { return ''; }
};
const walk = (dir, out = []) => {
  let ents = [];
  try { ents = fs.readdirSync(dir, { withFileTypes: true }); } catch { return out; }
  for (const e of ents) {
    if (['build', 'dist', 'third_party', 'node_modules', '.git', 'archive'].includes(e.name)) continue;
    if (e.name.startsWith('build-')) continue;
    const p = path.join(dir, e.name);
    if (e.isDirectory()) walk(p, out); else out.push(p);
  }
  return out;
};
const lines = (p) => { try { return fs.readFileSync(p, 'utf8').split('\n').length; } catch { return 0; } };

// ── 采集 ────────────────────────────────────────────────────────────
const version = read(path.join(ROOT, 'VERSION')).trim() || '(缺 VERSION)';
const facts = JSON.parse(read(FACTS, '{"parts":[],"ports":[],"points":[]}') || '{}');

const PARTS = [
  ['Stelarith-control-qt', '被控端（教室机 / 广播机）'],
  ['Stelarith-viewer-qt', '管理端（老师机 / 运维）'],
  ['Stelarith-cloud', '云端中转 + 注册 + 指令'],
  ['Stelarith-admin-server', '站点 API（账号 / 计划）'],
  ['Stelarith-shared-qml', '共享 QML（灵动岛 / 基座 / 门禁）'],
  ['ui/qtshadcn', 'QML 组件库（shadcn 体系）'],
];

function partRow(dir, desc) {
  const abs = path.join(ROOT, dir);
  if (!fs.existsSync(abs)) return null;
  const files = walk(abs);
  const byExt = {};
  let total = 0;
  for (const f of files) {
    const ext = path.extname(f).toLowerCase() || '(无)';
    if (!['.cpp', '.h', '.qml', '.js', '.mjs', '.iss'].includes(ext)) continue;
    byExt[ext] = (byExt[ext] || 0) + 1;
    total += lines(f);
  }
  // 只有自己是仓库根才算独立仓；admin-server / shared-qml / qtshadcn 是根仓内的目录，
  // 直接 git -C 会解析到根仓，把根仓的 251 项未提交挂到它们身上（2026-12-15 踩过）。
  const top = git(dir, ['rev-parse', '--show-toplevel']).replace(/\\/g, '/').toLowerCase();
  const self = abs.replace(/\\/g, '/').toLowerCase().replace(/\/$/, '');
  const own = top === self;
  const head = own ? git(dir, ['rev-parse', '--short', 'HEAD']) : '';
  const dirty = own ? git(dir, ['status', '--porcelain']).split('\n').filter(Boolean).length : null;
  return {
    dir, desc, own, head: head || '根仓内', dirty, total,
    mix: Object.entries(byExt).sort((a, b) => b[1] - a[1]).slice(0, 4)
      .map(([k, v]) => `${k} ${v}`).join(' · '),
  };
}

const parts = PARTS.map(([d, s]) => partRow(d, s)).filter(Boolean);

function domains() {
  const src = path.join(ROOT, 'Stelarith-control-qt', 'src');
  let ents = [];
  try { ents = fs.readdirSync(src, { withFileTypes: true }); } catch { return []; }
  return ents.filter((e) => e.isDirectory()).map((e) => {
    const files = walk(path.join(src, e.name)).filter((f) => /\.(cpp|h)$/.test(f));
    return { name: e.name, n: files.length, lines: files.reduce((s, f) => s + lines(f), 0) };
  }).sort((a, b) => b.lines - a.lines);
}

function recent() {
  const repos = ['Stelarith-control-qt', 'Stelarith-viewer-qt', 'Stelarith-cloud', '.'];
  return repos.map((r) => ({
    repo: r === '.' ? '(根仓)' : r,
    rows: git(r, ['log', '-5', '--date=format:%m-%d', '--format=%ad|%h|%s']).split('\n').filter(Boolean)
      .map((l) => { const [d, h, s] = l.split('|'); return { d, h, s }; }),
  })).filter((x) => x.rows.length);
}

function gates() {
  const dir = path.join(ROOT, 'Stelarith-shared-qml', 'scripts');
  let list = [];
  try { list = fs.readdirSync(dir).filter((f) => /^test-.*\.mjs$/.test(f)); } catch { return []; }
  return list.sort().map((f) => `node Stelarith-shared-qml/scripts/${f}`);
}

function debt() {
  const p = path.join(ROOT, 'Stelarith-shared-qml', 'scripts', 'fixtures', 'oversize-legacy.json');
  try {
    const j = JSON.parse(read(p));
    const files = j.files || {};
    const keys = Object.keys(files);
    const p1 = keys.filter((k) => (files[k].priority || '').toUpperCase() === 'P1');
    return { total: keys.length, p1, updated: j.updated || '' };
  } catch { return { total: 0, p1: [], updated: '' }; }
}

function docIndex() {
  const out = [];
  const agents = read(path.join(ROOT, 'AGENTS.md'));
  const secs = [...agents.matchAll(/^##\s+(\d+[.\d]*\s+.+)$/gm)].map((m) => m[1].trim());
  if (secs.length) out.push({ title: 'AGENTS.md（工程铁律）', items: secs });
  const docs = [];
  try {
    for (const f of fs.readdirSync(path.join(ROOT, 'docs'))) {
      if (!f.endsWith('.md')) continue;
      docs.push('docs/' + f);
    }
  } catch { /* 无 docs */ }
  docs.push('PROJECT_MAP.md', 'docs/wiki/facts.json', 'docs/releases/');
  out.push({ title: '现行文档', items: docs.sort() });
  return out;
}

const DATA = {
  version, generatedAt: new Date().toLocaleString('zh-CN', { hour12: false }),
  parts, domains: domains(), recent: recent(), gates: gates(), debt: debt(), docs: docIndex(),
  facts,
};

// ── Markdown（给人和 AI 读）────────────────────────────────────────────
function toMd(d) {
  const L = [];
  L.push(`# 星集控 · 项目 Wiki`, '');
  L.push(`> 本文件由 \`node scripts/gen-wiki.mjs\` 生成（${d.generatedAt}），**不要手改**；`);
  L.push(`> 改代码/改 \`docs/wiki/facts.json\` 后重跑。面向人类与 AI 同一份事实。`, '');
  L.push('> **这是「数据快照」，不是读物。** 要读的文档（总览 / 安装 / 架构 / 开发 / 发版 / 排障）在官网 `/docs`，',
    '> 源文件 `Stelarith-website/stelarith/content/docs/08~13-星集控*.md`。', '');
  L.push(`- 当前版本：**${d.version}**（四段 \`大版.中版.小版.补丁\`，真源 \`VERSION\`）`);
  L.push(`- 工程铁律：\`AGENTS.md\`；模块职责：见下表；命令：见「构建与门禁」`, '');

  L.push('## 部件', '', '| 目录 | 是什么 | HEAD | 未提交 | 源码行数 | 构成 |', '|---|---|---|---|---|---|');
  for (const p of d.parts) {
    const dirty = p.dirty === null ? '' : String(p.dirty);
    L.push(`| \`${p.dir}\` | ${p.desc} | \`${p.head}\` | ${dirty} | ${p.total} | ${p.mix} |`);
  }
  L.push('');

  if (d.facts.points?.length) {
    L.push('## 关键路径与地址', '', '| 项 | 值 | 说明 |', '|---|---|---|');
    for (const x of d.facts.points) L.push(`| ${x.name} | \`${x.value}\` | ${x.note || ''} |`);
    L.push('');
  }
  if (d.facts.ports?.length) {
    L.push('## 端口', '', '| 端口 | 用途 |', '|---|---|');
    for (const x of d.facts.ports) L.push(`| ${x.port} | ${x.use} |`);
    L.push('');
  }

  L.push('## 构建与门禁', '', '```powershell');
  for (const c of (d.facts.commands || [])) L.push(c);
  for (const g of d.gates) L.push(g);
  L.push('```', '');
  L.push('门禁红了先修或拆债，不许放宽判定、不许 \`--update-whitelist\` 洗白。', '');

  L.push('## 被控端领域模块（按源码行数）', '', '| 目录 | 文件 | 行数 |', '|---|---|---|');
  for (const x of d.domains) L.push(`| \`${x.name}/\` | ${x.n} | ${x.lines} |`);
  L.push('');

  L.push('## 已知技术债', '');
  L.push(`- 文件规模台账：**${d.debt.total}** 项（\`Stelarith-shared-qml/scripts/fixtures/oversize-legacy.json\`，${d.debt.updated}）`);
  if (d.debt.p1.length) L.push(`- P1 优先：${d.debt.p1.slice(0, 8).map((x) => `\`${x}\``).join('、')}`);
  L.push('- 台账只许变短：拆完一项删一项。', '');

  L.push('## 文档索引', '');
  for (const g of d.docs) {
    L.push(`### ${g.title}`, '');
    for (const i of g.items) L.push(`- ${i}`);
    L.push('');
  }

  L.push('## 最近提交', '');
  for (const r of d.recent) {
    L.push(`### ${r.repo}`, '');
    for (const c of r.rows) L.push(`- \`${c.h}\` ${c.d} ${c.s}`);
    L.push('');
  }
  return L.join('\n');
}

// ── HTML（给人看；浅色基线 AGENTS §12.1）────────────────────────────────
const esc = (s) => String(s).replace(/[&<>"]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]));

function toHtml(d) {
  const sec = (id, title, body) => `<section id="${id}"><h2>${esc(title)}</h2>${body}</section>`;
  const table = (head, rows) => `<table><thead><tr>${head.map((h) => `<th>${esc(h)}</th>`).join('')}</tr></thead><tbody>${rows.map((r) => `<tr>${r.map((c) => `<td>${c}</td>`).join('')}</tr>`).join('')}</tbody></table>`;

  const nav = [
    ['parts', '部件'], ['points', '关键路径'], ['ports', '端口'], ['build', '构建与门禁'],
    ['domains', '领域模块'], ['debt', '技术债'], ['docs', '文档索引'], ['recent', '最近提交'],
  ];

  const body = [
    sec('parts', '部件', table(
      ['目录', '是什么', 'HEAD', '未提交', '源码行数'],
      d.parts.map((p) => [`<code>${esc(p.dir)}</code>`, esc(p.desc), `<code>${esc(p.head)}</code>`, p.dirty === null ? '—' : String(p.dirty), String(p.total)]),
    )),
    d.facts.points?.length ? sec('points', '关键路径与地址', table(
      ['项', '值', '说明'], d.facts.points.map((x) => [esc(x.name), `<code>${esc(x.value)}</code>`, esc(x.note || '')]))) : '',
    d.facts.ports?.length ? sec('ports', '端口', table(
      ['端口', '用途'], d.facts.ports.map((x) => [`<code>${x.port}</code>`, esc(x.use)]))) : '',
    sec('build', '构建与门禁', `<pre>${esc([...(d.facts.commands || []), ...d.gates].join('\n'))}</pre>`),
    sec('domains', '被控端领域模块', table(
      ['目录', '文件', '行数'], d.domains.map((x) => [`<code>${esc(x.name)}/</code>`, String(x.n), String(x.lines)]))),
    sec('debt', '已知技术债', `<p>文件规模台账 <b>${d.debt.total}</b> 项（${esc(d.debt.updated)}）。拆完一项删一项，台账只许变短。</p>` +
      (d.debt.p1.length ? `<p>P1：${d.debt.p1.slice(0, 8).map((x) => `<code>${esc(x)}</code>`).join('、')}</p>` : '')),
    sec('docs', '文档索引', d.docs.map((g) => `<h3>${esc(g.title)}</h3><ul>${g.items.map((i) => `<li>${esc(i)}</li>`).join('')}</ul>`).join('')),
    sec('recent', '最近提交', d.recent.map((r) => `<h3>${esc(r.repo)}</h3><ul>${r.rows.map((c) => `<li><code>${esc(c.h)}</code> ${esc(c.d)} ${esc(c.s)}</li>`).join('')}</ul>`).join('')),
  ].join('\n');

  return `<!doctype html><html lang="zh-CN"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>星集控 · 项目 Wiki</title><style>
:root{--bg:#f4f4f6;--card:#fff;--fg:#18181b;--mute:#71717a;--line:#e6e6ea}
*{box-sizing:border-box}
body{margin:0;background:var(--bg);color:var(--fg);font:14px/1.65 system-ui,"Segoe UI","Microsoft YaHei",sans-serif}
.wrap{display:flex;gap:24px;max-width:1180px;margin:0 auto;padding:24px}
nav{position:sticky;top:24px;align-self:flex-start;width:170px;flex:0 0 170px}
nav a{display:block;padding:6px 10px;border-radius:8px;color:var(--mute);text-decoration:none}
nav a:hover{background:#fff;color:var(--fg)}
main{flex:1;min-width:0}
header{margin-bottom:16px}
h1{font-size:22px;margin:0 0 6px}
.meta{color:var(--mute);font-size:13px}
section{background:var(--card);border-radius:12px;padding:18px 20px;margin-bottom:16px;box-shadow:0 1px 3px rgba(0,0,0,.06)}
h2{font-size:15px;margin:0 0 12px}
h3{font-size:13px;margin:16px 0 6px;color:var(--mute);font-weight:600}
table{width:100%;border-collapse:collapse;font-size:13px}
th{text-align:left;color:var(--mute);font-weight:500;padding:6px 8px;border-bottom:1px solid var(--line)}
td{padding:6px 8px;border-bottom:1px solid var(--line);vertical-align:top}
tr:last-child td{border-bottom:0}
code{background:#f4f4f6;border-radius:4px;padding:1px 5px;font-family:ui-monospace,Consolas,monospace;font-size:12px}
pre{background:#fafafa;border-radius:8px;padding:12px;overflow:auto;font-size:12px;line-height:1.7}
ul{margin:0;padding-left:18px}
li{margin:3px 0;word-break:break-all}
@media(max-width:820px){.wrap{flex-direction:column;padding:16px}nav{position:static;width:100%;flex:none;display:flex;flex-wrap:wrap;gap:4px}}
</style></head><body><div class="wrap">
<nav>${nav.map(([id, t]) => `<a href="#${id}">${esc(t)}</a>`).join('')}</nav>
<main>
<header><h1>星集控 · 项目 Wiki</h1>
<div class="meta">版本 <b>${esc(d.version)}</b> ｜ 生成于 ${esc(d.generatedAt)} ｜ 由 <code>node scripts/gen-wiki.mjs</code> 自动采集，不要手改</div></header>
${body}
</main></div></body></html>`;
}

// ── 写盘 / 自检 ─────────────────────────────────────────────────────
const md = toMd(DATA);
const html = toHtml(DATA);
if (CHECK) {
  // generatedAt 每秒都在变，直接比字符串等于永远判过期（2026-12-16 修）。
  // 比对前把时间戳抹平，只看真正来自代码/文档的内容。
  const strip = (s) => s.replace(/\d{4}\/\d{1,2}\/\d{1,2}\s+\d{1,2}:\d{2}:\d{2}/g, '<time>');
  const oldMd = strip(read(path.join(OUT, 'index.md')));
  const oldHtml = strip(read(path.join(OUT, 'index.html')));
  if (oldMd !== strip(md) || oldHtml !== strip(html)) {
    console.error('✗ wiki 过期：跑 node scripts/gen-wiki.mjs 重新生成');
    process.exit(1);
  }
  console.log('✓ wiki 与当前代码一致');
  process.exit(0);
}
fs.mkdirSync(OUT, { recursive: true });
fs.writeFileSync(path.join(OUT, 'index.md'), md, 'utf8');
fs.writeFileSync(path.join(OUT, 'index.html'), html, 'utf8');
console.log(`✓ 已生成 docs/wiki/index.md（${md.split('\n').length} 行）与 index.html（${(html.length / 1024).toFixed(1)} KB）`);