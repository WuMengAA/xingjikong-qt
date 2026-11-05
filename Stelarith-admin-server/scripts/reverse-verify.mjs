// 反向验证（探针断言铁律）：把关键修复逐一退回坏版本，确认对应断言**确实变红**。
//
// 做法：把 src/ 与 tests/smoke.mjs 复制到工程内 .tmp-reverse-*（保证 node_modules 可见），
// 每个坏版本从干净副本恢复后再打一个精确补丁，跑临时 smoke.mjs（其 import 解析到临时 src）。
// 仓库原件**绝不动**；每轮用不同端口避免 TIME_WAIT 冲突；结束清理临时目录。
//
// 跑法：node scripts/reverse-verify.mjs
// 判据：干净版 0 失败；每个坏版本必须让「预期变红的那条」出现在 ✘ 行里。

import { cpSync, rmSync, mkdtempSync, readFileSync, writeFileSync, existsSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { tmpdir } from 'node:os';
import { spawn } from 'node:child_process';

const ROOT = dirname(dirname(fileURLToPath(import.meta.url)));
const NODE = process.execPath;
let PASS = 0, FAIL = 0;
const ok = (name, cond, extra = '') => {
  if (cond) { PASS += 1; console.log(`  ✔ ${name}`); }
  else { FAIL += 1; console.log(`  ✘ ${name} ${extra}`); }
};

/** 打补丁：old 必须命中且只命中一处，否则拒绝（防源码漂移导致假绿）。 */
function patch(file, oldStr, newStr, label) {
  const s = readFileSync(file, 'utf8');
  const n = s.split(oldStr).length - 1;
  if (n !== 1) throw new Error(`补丁锚点 ${label} 命中 ${n} 次（应为 1）：${file}`);
  writeFileSync(file, s.replace(oldStr, newStr), 'utf8');
}

/** 跑一次临时 smoke，返回 {exit, out, reds:[断言名]}。带硬超时防挂死。 */
function runSmoke(warDir, port) {
  return new Promise((resolve) => {
    const p = spawn(NODE, [join(warDir, 'tests', 'smoke.mjs')], {
      cwd: warDir,
      env: { ...process.env, ADMIN_JWT_SECRET: 'smoke-test-secret', SMOKE_PORT: String(port) },
      stdio: ['ignore', 'pipe', 'pipe'],
    });
    let out = '';
    p.stdout.on('data', (d) => { out += d.toString(); });
    p.stderr.on('data', (d) => { out += d.toString(); });
    // ★ 硬超时 25s：smoke 正常 ~1s。少了这道闸，一次 WS 等待挂住会让整轮
    //   反向验证永久卡死（本轮实测踩过：后台任务 240s 无输出）。
    const timer = setTimeout(() => {
      out += '\n[reverse] smoke 超时 25s，强制终止\n';
      try { p.kill('SIGKILL'); } catch { /* 已退出 */ }
    }, 25000);
    timer.unref?.();
    p.on('close', (code) => {
      clearTimeout(timer);
      const reds = [...out.matchAll(/✘ (.+?)(?:\s{2}|$)/gm)].map((m) => m[1].trim());
      resolve({ exit: code, out, reds });
    });
  });
}

/** 四个坏版本定义：label / 目标文件 / 精确补丁 / 必须变红的断言关键字。 */
const BADS = [
  {
    label: 'BAD-1 去掉 REST body schoolId 二次校验（跨租户下发会放行）',
    file: 'rest/routes.js',
    old: `    if (declared && !req.identity.tenantBypass && String(declared) !== String(req.identity.tenantId)) {
      reply.code(403);
      return { ok: false, code: 'FORBIDDEN', message: '跨租户下发被拒绝：schoolId 与身份不符' };
    }
    const sid = schoolOf(req, declared);`,
    new: `    const sid = schoolOf(req, declared);`,
    expect: 'A 校老师带 B 校 schoolId 被 TenantMiddleware 拦 403',
  },
  {
    label: 'BAD-2 初始设备表改回只查 tn_default（系统身份看不到真实租户）',
    file: 'gateway/auth.js',
    old: `  let all;
  if (ident.tenantBypass) {
    all = [];
    for (const s of await store.listSchools())
      all.push(...(await store.listDevices(s.id, null)));
  } else {
    all = await store.listDevices(ident.tenantId || 'tn_default', null);
  }`,
    new: `  const all = await store.listDevices(ident.tenantId || 'tn_default', null);`,
    expect: '初始设备表含 dev-A1',
  },
  {
    label: 'BAD-3 v1 被控端也回旧 registration-ok（协议兼容被破坏）',
    file: 'gateway/auth.js',
    old: `  snd(ws, ws.__v1 ? 'registered' : 'registration-ok', payload);`,
    new: `  snd(ws, 'registration-ok', payload);`,
    expect: 'v1 register 回 registered',
    guard: 'v1 register 回 registered',
  },
  {
    label: 'BAD-4 透传时丢掉 payload（零拷贝透传被破坏）',
    file: 'protocol/frame.js',
    old: `  if (parsed.framed) return parsed.raw;   // ★ 不解析、不重组、零拷贝`,
    new: `  if (parsed.framed) return parsed.raw.subarray(0, 3 + (parsed.header ? JSON.stringify(parsed.header).length : 0));`,
    expect: '帧透传字节完全一致',
    guard: '帧透传字节完全一致',
  },
];

async function main() {
  console.log('[reverse] 复制干净副本到临时目录…');
  const war = mkdtempSync(join(ROOT, '.tmp-reverse-'));
  const srcClean = join(war, 'src-clean');
  cpSync(join(ROOT, 'src'), srcClean, { recursive: true });
  // ★ 必须把 smoke.mjs 复制进 war：它 import '../src/server.js' 才会解析到
  //   war/src（工作副本，打了补丁的那份），而不是仓库原件。少了这步 spawn 直接
  //   "Cannot find module"，反向验证会假红（所有断言都不跑）。
  cpSync(join(ROOT, 'tests', 'smoke.mjs'), join(war, 'tests', 'smoke.mjs'), { recursive: true });
  // 带 type:module 的 package.json：Node 需要它把 .mjs 当 ESM（war 在工程内，
  // 本来能往上找到，但显式复制可杜绝目录层级变化导致的隐式依赖）。
  cpSync(join(ROOT, 'package.json'), join(war, 'package.json'));
  const srcWork = join(war, 'src');
  try {
    const prep = () => { rmSync(srcWork, { recursive: true, force: true }); cpSync(srcClean, srcWork, { recursive: true }); };

    // 干净基线
    prep();
    const clean = await runSmoke(war, 8861);
    ok('干净版 smoke 全绿（0 失败）', clean.exit === 0 && clean.reds.length === 0,
      `exit=${clean.exit} reds=${clean.reds.join('|')}\n     ${clean.out.split('\n').filter((l) => l.includes('异常') || l.includes('Error') || l.includes('结果')).slice(0, 5).join('\n     ')}`);

    // 逐个坏版本
    let port = 8862;
    for (const b of BADS) {
      prep();
      patch(join(srcWork, b.file), b.old, b.new, b.label);
      const r = await runSmoke(war, port++);
      const hit = r.reds.some((name) => name.includes(b.expect));
      ok(`${b.label} ⇒ 断言变红`, hit,
        `\n     exit=${r.exit} reds=[${r.reds.join(' | ')}]\n     ${r.out.split('\n').filter((l) => l.includes('✘') || l.includes('异常') || l.includes('超时')).slice(0, 5).join('\n     ')}`);
    }
  } finally {
    rmSync(war, { recursive: true, force: true, maxRetries: 3 });
  }
  console.log(`\n[reverse] 结果：${PASS} 通过 / ${FAIL} 失败`);
  process.exit(FAIL ? 1 : 0);
}

main().catch((e) => { console.error('[reverse] 异常：', e); process.exit(1); });
