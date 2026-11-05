// 更新日志反向验证（探针断言铁律）：把关键逻辑逐一退回坏版本，
// 确认对应断言**确实变红** —— 否则断言就是假阴性（本日已踩过两次）。
//
// 做法：把 src/changelog.js 复制到临时目录（它只依赖 node 内置模块，
// 无相对 import），每个坏版本从干净副本恢复后再打一个精确补丁，
// 用动态 import 加载坏模块跑同一组断言。仓库原件**绝不动**。
// 注意：复制后 defaultOtaDir() 会算错（相对 import.meta.url），所以断言
// 一律显式传 dir＝真实 Stelarith-cloud 目录。
//
// 跑法：node tests/_changelog_reverse.mjs
// 判据：干净版 0 失败；每个坏版本必须让「预期变红的那条」出现在失败列表里。

import { readFileSync, writeFileSync, mkdtempSync, rmSync, cpSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { tmpdir } from 'node:os';

const ROOT = dirname(dirname(fileURLToPath(import.meta.url)));       // Stelarith-admin-server/
const OTA_DIR = join(dirname(ROOT), 'Stelarith-cloud') + '/';        // 真实 OTA 清单目录
const SRC = join(ROOT, 'src', 'changelog.js');

/** 打补丁：old 必须命中且只命中一处，否则拒绝（防源码漂移导致假绿）。 */
function patch(file, oldStr, newStr, label) {
  const s = readFileSync(file, 'utf8');
  const n = s.split(oldStr).length - 1;
  if (n !== 1) throw new Error(`补丁锚点 ${label} 命中 ${n} 次（应为 1）：${file}`);
  writeFileSync(file, s.replace(oldStr, newStr), 'utf8');
}

/** 一组断言：返回失败名列表（空 = 全绿）。 */
async function probes(mod) {
  const fails = [];
  const t = (name, fn) => { try { if (!fn()) fails.push(name); } catch { fails.push(name); } };

  const alpha = mod.buildChangelog({ dir: OTA_DIR, product: 'agent', channel: 'alpha', limit: 6 });
  t('latest 带版本号', () => !!alpha.latest.version);
  t('latest 带非空 notes', () => alpha.latest.notes.length > 20);
  t('notes 保留真换行', () => alpha.latest.notes.includes('\n'));
  t('entries 是历史数组', () => Array.isArray(alpha.entries) && alpha.entries.length >= 1);

  // 未知渠道必须归一 stable（ota.json），不许回落到最新未晋升的 alpha 档。
  const unknown = mod.buildChangelog({ dir: OTA_DIR, product: 'agent', channel: 'no-such-channel' });
  t('未知渠道归一 stable', () => unknown.channel === 'stable');
  t('未知渠道 latest.channel 也是 stable', () => unknown.latest.channel === 'stable');

  // 空渠道同样归一 stable（不是 alpha）。
  const blank = mod.buildChangelog({ dir: OTA_DIR, product: 'agent', channel: '' });
  t('空渠道归一 stable', () => blank.channel === 'stable');

  // 坏清单目录不许抛（端点不能 500）。
  const broken = mod.buildChangelog({ dir: join(tmpdir(), 'no-such-ota-dir-xyz') + '/', product: 'agent' });
  t('坏目录不抛且 ok:true', () => broken.ok === true);

  return fails;
}

async function loadCopy(dir) {
  return import(pathToFileURL(join(dir, 'changelog.js')).href + `?t=${Date.now()}${Math.random()}`);
}

const CLEAN = mkdtempSync(join(tmpdir(), 'clog-clean-'));
cpSync(SRC, join(CLEAN, 'changelog.js'));
const base = readFileSync(SRC, 'utf8');

// 坏版本定义：anchor 必须在 base 里命中唯一一次。
const BADS = [
  {
    label: 'BAD-1 notes 不取（永远空串）',
    patch: ['notes: typeof p.notes === \'string\' ? p.notes : \'\',',
            'notes: \'\','],
    expect: 'latest 带非空 notes',
  },
  {
    label: 'BAD-2 notes 吞掉换行（替换成空格）',
    patch: ['notes: typeof p.notes === \'string\' ? p.notes : \'\',',
            'notes: (typeof p.notes === \'string\' ? p.notes : \'\').replace(/\\n/g, \' \'),'],
    expect: 'notes 保留真换行',
  },
  {
    label: 'BAD-3 未知渠道回落 alpha（绕过晋升纪律）',
    patch: [`return Object.prototype.hasOwnProperty.call(CHANNEL_FILES, key) ? key : 'stable';`,
            `return Object.prototype.hasOwnProperty.call(CHANNEL_FILES, key) ? key : 'alpha';`],
    expect: '未知渠道归一 stable',
  },
  {
    label: 'BAD-4 buildChangelog 不用 normalizeChannel（直取 channel）',
    patch: ["  const prod = KNOWN_PRODUCTS.includes(product) ? product : 'agent';\n  const ch = normalizeChannel(channel);",
            "  const prod = KNOWN_PRODUCTS.includes(product) ? product : 'agent';\n  const ch = CHANNEL_FILES[channel] ? channel : 'alpha';"],
    expect: '空渠道归一 stable',
  },
];

let FAIL = 0;
try {
  const cleanFails = await probes(await loadCopy(CLEAN));
  if (cleanFails.length) {
    FAIL += 1;
    console.log(`  ✘ 干净版必须 0 失败，实际 ${cleanFails.length}: ${cleanFails.join(' / ')}`);
  } else {
    console.log('  ✔ 干净版 0 失败');
  }

  for (const bad of BADS) {
    const war = mkdtempSync(join(tmpdir(), 'clog-bad-'));
    try {
      writeFileSync(join(war, 'changelog.js'), base, 'utf8');
      patch(join(war, 'changelog.js'), bad.patch[0], bad.patch[1], bad.label);
      const fails = await probes(await loadCopy(war));
      if (fails.includes(bad.expect)) {
        console.log(`  ✔ ${bad.label} ⇒ 变红「${bad.expect}」（共红 ${fails.length} 条）`);
      } else {
        FAIL += 1;
        console.log(`  ✘ ${bad.label} ⇒ 预期「${bad.expect}」没红（实际红：${fails.join(' / ') || '无'}）`);
      }
    } catch (e) {
      FAIL += 1;
      console.log(`  ✘ ${bad.label} ⇒ ${e.message}`);
    } finally {
      rmSync(war, { recursive: true, force: true, maxRetries: 3 });
    }
  }
} finally {
  rmSync(CLEAN, { recursive: true, force: true, maxRetries: 3 });
}

console.log(FAIL === 0 ? '\nREVERSE PASS' : `\nREVERSE FAIL (${FAIL})`);
process.exitCode = FAIL === 0 ? 0 : 1;
