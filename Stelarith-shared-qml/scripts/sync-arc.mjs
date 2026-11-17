// 星集控 · arc 移植版 QML 共享真源同步器（2026-11-18）
// 真源：Stelarith-shared-qml/arc/（viewer 新版组件 + control 设备专属 ArcLab 层 + 统一 qmldir）
// 落点：Stelarith-control-qt/qml/arclab/ 与 Stelarith-viewer-qt/qml/pages/home/arc/
// 语义：只补落点缺失文件，不写已跟踪副本；构建期由 CMake copy_directory 覆盖运行件。
// 这样源码树保持干净（control/qml/arclab 149 件已跟踪，不制造他线 diff）。
// 用法：node scripts/sync-arc.mjs [--check]
//   --check 只校验不一致并返回 exit 1（供门禁/人工核对）；默认写模式覆盖落点。
import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';

const HERE = path.dirname(new URL(import.meta.url).pathname.replace(/^\/([A-Za-z]:)/, '$1'));
// scripts/ 的父是 Stelarith-shared-qml/，再父是仓库根
const ROOT = path.resolve(HERE, '..', '..');
const SRC = path.join(ROOT, 'Stelarith-shared-qml', 'arc');
const TARGETS = [
  path.join(ROOT, 'Stelarith-control-qt', 'qml', 'arclab'),
  path.join(ROOT, 'Stelarith-viewer-qt', 'qml', 'pages', 'home', 'arc'),
];
const SKIP = new Set(['MANIFEST.json', 'sync-arc.mjs']);
const check = process.argv.includes('--check');
// --force：显式覆盖已存在的落点副本（control 的 149 件已跟踪，默认绝不写，避免造他线 diff）
const force = process.argv.includes('--force');

if (!fs.existsSync(path.join(SRC, 'qmldir'))) {
  console.error('[sync-arc] 真源缺失：' + SRC);
  process.exit(2);
}
const hash = p => crypto.createHash('sha256').update(fs.readFileSync(p)).digest('hex');
const files = fs.readdirSync(SRC).filter(f => !SKIP.has(f) && fs.statSync(path.join(SRC, f)).isFile()).sort();
let diff = 0, applied = 0, staleOnly = 0;
for (const tgt of TARGETS) {
  if (!fs.existsSync(tgt)) { console.log('[sync-arc] 落点不存在，跳过：' + tgt); continue; }
  for (const f of files) {
    const s = path.join(SRC, f), d = path.join(tgt, f);
    const missing = !fs.existsSync(d);
    const stale = !missing && hash(s) !== hash(d);
    if (missing || (stale && force)) {
      diff++;
      if (!check) { fs.copyFileSync(s, d); applied++; }
    } else if (stale) {
      staleOnly++;
    }
  }
}
console.log('[sync-arc] mode=' + (check ? 'check' : force ? 'force-write' : 'fill-only') + ' files=' + files.length + ' targets=' + TARGETS.length + ' apply=' + diff + ' stale-kept=' + staleOnly + (check ? '' : ' applied=' + applied));
if (staleOnly > 0) console.log('[sync-arc] 提示：' + staleOnly + ' 个已跟踪/已存在副本与真源不同；需统一时显式加 --force（会改 control 仓 149 个已跟踪文件）。');
if (check && diff > 0) {
  console.error('[sync-arc] 落点与真源不一致：请运行 node Stelarith-shared-qml/scripts/sync-arc.mjs 同步');
  process.exit(1);
}
