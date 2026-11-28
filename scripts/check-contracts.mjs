// 星集控 · 契约防漂移门禁（2026-11-29）
//
// 只做“冻结面还在不在”的低成本检查：
//   · 契约文件存在，且状态是 FROZEN
//   · 通知 API 的端点/错误码仍在云端源码里
//   · 校区/设备契约引用的组织/绑班/设备出口仍在源码里
//
// 它不替代语义评审，也不检查生产已打补丁但本地源码未合入的字段
// （见 docs/contracts/campus-device-v2.md §6）。这些字段补齐后应升级为字段级检查。
//
// 用法：node scripts/check-contracts.mjs

import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const failures = [];
const passes = [];

function read(rel) {
  const abs = path.join(ROOT, rel);
  if (!fs.existsSync(abs)) {
    failures.push(`缺文件：${rel}`);
    return '';
  }
  return fs.readFileSync(abs, 'utf8');
}

function mustContain(text, needle, label) {
  if (text.includes(needle)) {
    passes.push(label);
  } else {
    failures.push(`${label}：源码里找不到 ${needle}`);
  }
}

function mustNotContain(text, needle, label) {
  if (!text.includes(needle)) {
    passes.push(label);
  } else {
    failures.push(`${label}：仍包含已退役标记 ${needle}`);
  }
}

// ── 1. 契约文件与冻结状态 ─────────────────────────────────────────────
const contractIndex = read('docs/contracts/README.md');
const notificationContract = read('docs/contracts/notification-api-v1.md');
const campusContract = read('docs/contracts/campus-device-v2.md');
const campusCanonical = read('docs/校区与设备-数据模型与API-v2-2026-11-28.md');

for (const [label, text] of [
  ['契约索引', contractIndex],
  ['通知契约', notificationContract],
  ['校区/设备契约', campusContract],
  ['校区/设备详规', campusCanonical],
]) {
  if (text.includes('FROZEN')) passes.push(`${label} 已标记 FROZEN`);
  else failures.push(`${label} 未标记 FROZEN`);
}

for (const [label, text] of [
  ['通知契约', notificationContract],
  ['校区/设备契约', campusContract],
]) {
  mustNotContain(text, '待评审', `${label} 无待评审`);
  mustNotContain(text, '状态：draft', `${label} 无 draft`);
}

// ── 2. 通知 API 冻结面 ─────────────────────────────────────────────────
const cloudIndex = read('Stelarith-cloud/src/index.js');
const registry = read('Stelarith-cloud/src/registry.js');

mustContain(cloudIndex, "u.pathname === '/api/instructions'", '通知下发端点');
mustContain(cloudIndex, "u.pathname === '/api/instructions/notice'", '通知回执端点');
for (const code of ['CM1002', 'PV4002', 'DV3001', 'DV3002', 'AU1003']) {
  mustContain(cloudIndex, code, `通知错误码 ${code}`);
}
mustContain(registry, 'recordResult', '回执落库入口');

// ── 3. 校区/设备冻结面（只查已在源码的面）────────────────────────────────
const orgApi = read('Stelarith-cloud/src/org-api.js');
mustContain(cloudIndex, "startsWith('/api/org/')", '组织 API 鉴权入口');
for (const action of ['campuses', 'classes', 'campus/upsert', 'class/attach', 'class/move']) {
  mustContain(orgApi, `'${action}'`, `组织接口 ${action}`);
}

mustContain(cloudIndex, "u.pathname === '/api/devices'", '设备列表端点');
mustContain(cloudIndex, "u.pathname === '/api/device/bind-class'", '设备绑班端点');
mustContain(cloudIndex, "startsWith('/api/class/')", '班级域端点');

// ── 输出 ───────────────────────────────────────────────────────────────
console.log('星集控 · 契约门禁');
for (const p of passes) console.log(`  PASS  ${p}`);
if (failures.length) {
  console.error('\n失败项：');
  for (const f of failures) console.error(`  FAIL  ${f}`);
  console.error(`\n结果：${passes.length} 通过 / ${failures.length} 失败`);
  process.exit(1);
}
console.log(`\n结果：${passes.length} 通过 / 0 失败`);
