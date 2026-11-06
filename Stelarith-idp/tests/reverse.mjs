// 反向验证：把产品代码注入 7 个坏版本，逐一确认主测试的对应断言确实变红。
// 判据（防两种假象）：
//   - 目标测试必须出现在 ✖ 列表（断言有鉴别力，不是「坏版本照样全绿」的假阴性）；
//   - 同时仍有 >=3 个测试 ✔（证明不是语法崩/全盘崩造成的假阳性）。
// 跑法：node tests/reverse.mjs（或 npm run test:reverse）
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const ROOT = path.dirname(path.dirname(fileURLToPath(import.meta.url)));
const SRC = path.join(ROOT, 'src');
const TESTS = path.join(ROOT, 'tests');

const WAR = fs.mkdtempSync(path.join(os.tmpdir(), 'idp-reverse-'));
const W_SRC = path.join(WAR, 'src');
const W_TESTS = path.join(WAR, 'tests');
fs.cpSync(SRC, W_SRC, { recursive: true });
fs.cpSync(TESTS, W_TESTS, { recursive: true });
// 反向脚本自身也被 cp 进去了，跑测试时用 --test 指定具体文件，不会递归。
// 临时目录在 %TEMP%，向上找不到仓库里的 node_modules ⇒ 必须显式建 junction，
// 否则 L2 的 `import fastify` 会 ERR_MODULE_NOT_FOUND，BASE 直接崩（假阳性）。
const depTarget = path.resolve(ROOT, '../Stelarith-admin-server/node_modules');
if (!fs.existsSync(path.join(WAR, 'node_modules'))) {
  fs.symlinkSync(depTarget, path.join(WAR, 'node_modules'), 'junction');
}

/** 精确替换：锚点必须恰好命中 1 次，否则拒绝执行（防源码漂移后假绿）。 */
function patch(file, from, to) {
  const p = path.join(W_SRC, file);
  const s = fs.readFileSync(p, 'utf8');
  const n = s.split(from).length - 1;
  if (n !== 1) throw new Error(`锚点命中 ${n} 次（应为 1）：${file} :: ${from.slice(0, 60)}`);
  fs.writeFileSync(p, s.replace(from, to), 'utf8');
}

const BADS = [
  {
    id: 'nosingle',
    desc: 'CodeStore.consume 不删 code（破坏授权码单次使用）',
    file: 'tokens.js',
    from: '    this.map.delete(code);           // 单次使用：先删再判过期',
    to: '    // BAD: 不删 code（重放可无限换 token）',
    expectRed: ['L1 tokens', 'L2 完整链路'],
  },
  {
    id: 'noredirect',
    desc: 'validateRedirectUri 不匹配时放行（把 code 送给任意域名）',
    file: 'clients.js',
    from: '  // 不匹配必须硬失败：回拨地址是授权码唯一的投递出口，放行 = 把 code 送给别人的域名。\n  return false;',
    to: '  // BAD: 不匹配也放行\n  return true;',
    expectRed: ['L1 clients'],
  },
  {
    id: 'noscrypt',
    desc: 'verifyLogin 不比对密码哈希',
    file: 'account-store.js',
    from: '    if (a.length !== b.length || !crypto.timingSafeEqual(a, b)) return null;',
    to: '    // BAD: 跳过密码比对',
    expectRed: ['L1 account-store'],
  },
  {
    id: 'noambiguity',
    desc: 'findUserByIdentifier 模糊查询命多条时取第一条（破坏 fail-closed）',
    file: 'account-store.js',
    from: '    if (nameRows.length === 1) return this._rowToUser(nameRows[0]);',
    to: '    if (nameRows.length >= 1) return this._rowToUser(nameRows[0]); // BAD: 歧义也放行',
    expectRed: ['L1 account-store'],
  },
  {
    id: 'notokencompat',
    desc: 'token 端点去掉 token 字段（桌面端读 token，会逼重装）',
    file: 'oauth.js',
    from: '      token: accessToken,\n',
    to: '      // BAD: 去掉 token 兼容字段\n',
    expectRed: ['L1 oauth', 'L2 完整链路'],
  },
  {
    id: 'noentitlements',
    desc: 'userinfo 不回 entitlements（星集控使用权丢失）',
    file: 'oauth.js',
    from: '      // 迁移期只读透出「星集控使用权及相关权利」；权利清单/写入接口等点单。\n      entitlements,',
    to: '      // BAD: 权利不回\n',
    expectRed: ['L1 oauth', 'L2 完整链路'],
  },
  {
    // 教训：脱敏真实发生在 SQL 层（SELECT 不含 secret 列），map 里的
    // `secret: undefined` 只是冗余防线。只改 map 层（r 里没有 secret 列）
    // 永远不会泄露，断言会假绿 ⇒ 坏版本必须同时把 SELECT 改成 SELECT *
    // 并去掉 map 脱敏。反向验证必须改到「真正的实现点」。
    id: 'secretleak',
    desc: '/oauth/clients 把 secret 列查出来且不脱敏（密钥泄露）',
    file: 'routes.js',
    from: "    const rows = accounts.db.prepare('SELECT id,name,description,loopback,scopes,default_scope,enabled FROM oauth_clients').all();\n    return { ok: true, clients: rows.map((r) => ({ ...r, secret: undefined })) };",
    to: "    const rows = accounts.db.prepare('SELECT * FROM oauth_clients').all();\n    return { ok: true, clients: rows.map((r) => ({ ...r })) }; // BAD: 回传密钥",
    expectRed: ['L2 完整链路'],
  },
];

function runTests() {
  const r = spawnSync(process.execPath, ['--test', path.join(W_TESTS, 'idp.test.mjs')], {
    cwd: WAR, encoding: 'utf8', maxBuffer: 8 * 1024 * 1024,
  });
  const out = `${r.stdout || ''}\n${r.stderr || ''}`;
  const red = [...out.matchAll(/✖ (.+?) \(/g)].map((m) => m[1].trim());
  const green = [...out.matchAll(/✔ (.+?) \(/g)].map((m) => m[1].trim());
  return { code: r.status, red, green, out };
}

let pass = 0, fail = 0;
const results = [];
try {
  // 基线：干净副本必须全绿（否则反向验证本身不可信）
  const base = runTests();
  if (base.code !== 0 || base.green.length < 6) {
    results.push(`[BASE] FAIL 干净副本未全绿：code=${base.code} green=${base.green.length} red=${base.red.join(',')}`);
    console.log(base.out.slice(-2000));
    fail++;
  } else {
    results.push(`[BASE] PASS 干净副本 ${base.green.length}/6 全绿`);
    pass++;
  }

  for (const b of BADS) {
    // 备份好文件 → 注入坏版本 → 跑 → 还原
    const p = path.join(W_SRC, b.file);
    const good = fs.readFileSync(p, 'utf8');
    try {
      patch(b.file, b.from, b.to);
      const r = runTests();
      const hit = b.expectRed.every((name) => r.red.some((x) => x.includes(name)));
      const notCollapsed = r.green.length >= 3;
      const ok = hit && notCollapsed && r.code !== 0;
      results.push(`[${b.id}] ${ok ? 'PASS' : 'FAIL'} 红=${r.red.length} 绿=${r.green.length} | ${b.desc}`);
      if (!ok) {
        results.push(`   期望红=${JSON.stringify(b.expectRed)} 实际红=${JSON.stringify(r.red)}`);
        console.log(r.out.slice(-1500));
        fail++;
      } else pass++;
    } catch (e) {
      results.push(`[${b.id}] FAIL 补丁异常：${e.message}`);
      fail++;
    } finally {
      fs.writeFileSync(p, good, 'utf8');
    }
  }
} finally {
  try { fs.rmSync(WAR, { recursive: true, force: true, maxRetries: 4 }); } catch { /* 忽略 */ }
}

console.log('\n===== IDP 反向验证 =====');
for (const r of results) console.log(r);
console.log(`RESULT ${fail === 0 ? 'PASS' : 'FAIL'}  pass=${pass} fail=${fail}`);
process.exitCode = fail === 0 ? 0 : 1;
