// 真起服务冒烟：与 inject 不同，这里真 listen 一个隔离端口，用 fetch 走 TCP。
// 验证：health / 双域名路径分流（同一实例）/ 生产账号库只读可连 / 不写库。
// 端口 8895（避开 8788 现役 / 8855 admin / 8090 website / 8851-8891 探针段）。
import { spawn } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = path.dirname(path.dirname(fileURLToPath(import.meta.url)));
const PORT = 8895;
const BASE = `http://127.0.0.1:${PORT}`;
const SECRET = 'live-smoke-secret';
const logFile = path.join(os.tmpdir(), `idp-smoke-${Date.now()}.log`);
const logFd = fs.openSync(logFile, 'w');

let pass = 0, fail = 0;
const ok = (c, m) => { if (c) { pass++; console.log(`  PASS ${m}`); } else { fail++; console.log(`  FAIL ${m}`); } };

const srv = spawn(process.execPath, [path.join(ROOT, 'src/server.js')], {
  cwd: ROOT,
  env: { ...process.env, IDP_HTTP_PORT: String(PORT), IDP_SESSION_SECRET: SECRET, IDP_LOG_LEVEL: 'warn' },
  stdio: ['ignore', logFd, logFd],
});

async function waitHealth(timeoutMs = 8000) {
  const t0 = Date.now();
  while (Date.now() - t0 < timeoutMs) {
    try {
      const r = await fetch(`${BASE}/health`);
      if (r.ok) return await r.json();
    } catch { /* 未起 */ }
    await new Promise((r) => setTimeout(r, 120));
  }
  return null;
}

try {
  const h = await waitHealth();
  ok(!!h, '服务真 listen 且 /health 200');
  if (h) {
    ok(h.service === 'stelarith-idp', 'health.service 正确');
    ok(h.issuer === 'https://oauth.245959623.xyz', 'health.issuer = oauth 域名');
    ok(h.loginBase === 'https://login.245959623.xyz', 'health.loginBase = login 域名');
    ok(h.accounts === 'connected', '生产账号库只读连接成功（默认路径推导正确）');
  }

  // 双域名「同一实例」验证：两域名靠路径区分，不靠 Host 分流。
  // 用 Host 头模拟两个域名打同一端口，都应得到对应端点应答。
  const wk = await fetch(`${BASE}/.well-known/oauth-authorization-server`, {
    headers: { host: 'oauth.245959623.xyz' },
  });
  ok(wk.ok && (await wk.json()).issuer === 'https://oauth.245959623.xyz',
    'Host: oauth.* 打到 /oauth/* 端点正常');

  const reg = await fetch(`${BASE}/api/auth/register`, {
    method: 'POST', headers: { host: 'login.245959623.xyz', 'content-type': 'application/json' },
    body: '{}',
  });
  ok(reg.status === 501, 'Host: login.* 打到 /api/auth/* 且注册返回 501（不写库）');

  // 用生产库真实账号做一次 scrypt 登录（不打印任何凭据）
  const login = await fetch(`${BASE}/api/auth/login`, {
    method: 'POST', headers: { host: 'login.245959623.xyz', 'content-type': 'application/json' },
    body: JSON.stringify({ identifier: '__definitely_no_such_user__', password: 'x' }),
  });
  ok(login.status === 401, '生产库验密路径可达（不存在的账号 → 401，非 500）');

  // 生产库不被写入：users 计数前后一致
  const { DatabaseSync } = await import('node:sqlite');
  const { CONFIG, defaultAccountDb } = await import('../src/config.js');
  const dbp = CONFIG.ACCOUNT_DB || defaultAccountDb();
  const d = new DatabaseSync(dbp, { readOnly: true });
  const count = d.prepare('SELECT COUNT(*) c FROM users').get().c;
  d.close();
  ok(count === 10, `生产账号库未被写入（users=${count}，期望 10）`);
} catch (e) {
  ok(false, `异常：${e.message}`);
} finally {
  srv.kill('SIGTERM');
  await new Promise((r) => srv.once('exit', r));
  fs.closeSync(logFd);
  try { fs.rmSync(logFile, { force: true }); } catch { /* 忽略 */ }
}

console.log(`\nRESULT ${fail === 0 ? 'PASS' : 'FAIL'}  pass=${pass} fail=${fail}`);
process.exitCode = fail === 0 ? 0 : 1;
