// 开发者后台 + SQLite 真库 · 集成测试（真起服务、真 HTTP、真落盘、真重启）。
//
// 为什么不用 mock：要证明的是「HTTP → 鉴权 → 路由 → SQLite 文件」这条真链，
// 且重启后回读到的确实是磁盘上的行（不是进程内那份）。
//
// 隔离：ADMIN_DB_FILE 指到系统临时目录，跑完删除；端口 18870 不与 8788/8855/18861 冲突。
// ⚠️ 显式 ADMIN_DB_FILE 优先于 isTestProcess()，故 node --test 子进程里也走真文件库。

import test from 'node:test';
import assert from 'node:assert/strict';
import { createHmac } from 'node:crypto';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { unlinkSync, existsSync, readdirSync } from 'node:fs';

const DB = join(tmpdir(), 'stelarith_dev_console_test_' + process.pid + '.db');
const PORT = 18870;
const SECRET = 'dev-console-test-jwt-secret';

// config.js 在模块评估期读 env，必须先设再动态 import。
process.env.ADMIN_DB_FILE = DB;
process.env.ADMIN_JWT_SECRET = SECRET;
process.env.NODE_ENV = 'test';

const { build } = await import('../src/server.js');
const { CONFIG } = await import('../src/config.js');

const H = { authorization: 'Bearer ' + CONFIG.ADMIN_TOKEN, 'content-type': 'application/json' };
const base = 'http://127.0.0.1:' + PORT;

async function j(method, path, body, headers) {
  const r = await fetch(base + path, {
    method, headers: headers || H,
    body: body === undefined ? undefined : JSON.stringify(body),
  });
  let b;
  try { b = await r.json(); } catch { b = null; }
  return { status: r.status, body: b };
}
function get(path, headers) { return j('GET', path, undefined, headers); }
function post(path, body, headers) { return j('POST', path, body, headers); }

function makeJwt() {
  const b64 = (o) => Buffer.from(JSON.stringify(o)).toString('base64url');
  const h = b64({ alg: 'HS256', typ: 'JWT' });
  const p = b64({ sub: 'teacher-1', tenantId: 'school-A', scopes: {}, exp: Math.floor(Date.now() / 1000) + 3600 });
  const s = createHmac('sha256', SECRET).update(h + '.' + p).digest('base64url');
  return h + '.' + p + '.' + s;
}

function cleanup() {
  for (const f of [DB, DB + '-wal', DB + '-shm']) { try { unlinkSync(f); } catch {} }
  try {
    for (const f of readdirSync(join(tmpdir()))) {
      if (f.startsWith('admin-') && f.endsWith('.db')) { try { unlinkSync(join(tmpdir(), f)); } catch {} }
    }
  } catch {}
}

test('开发者后台：真 HTTP 全链 + 重启不丢 + 只读防写', async (t) => {
  cleanup();
  let srv;
  try {
    srv = await build({ port: PORT, host: '127.0.0.1' });
    assert.equal(srv.store.kind(), 'sqlite', '后端必须是真 SQLite');
    assert.equal(srv.backends.db, 'sqlite');
    assert.ok(srv.dbFile === DB, '库文件必须是隔离的临时文件，不是生产库');
    t.after(async () => { if (srv && !srv.__closed) await srv.close(); cleanup(); });

    // ① 用户裁决：不提供 HTML 页面，这组是纯后端 API（不再断言静态页）
    //    端点清单以 /api/dev/* 为准，UI 由产品前端自行对接。

    // ② 鉴权：无令牌 / 错令牌 401
    assert.equal((await get('/api/dev/status', {})).status, 401);
    assert.equal((await get('/api/dev/status', { authorization: 'Bearer wrong' })).status, 401);

    // ③ 人的身份（JWT）一律 403，不给「过滤一下就行」的松口子
    const r403 = await get('/api/dev/status', { authorization: 'Bearer ' + makeJwt() });
    assert.equal(r403.status, 403, JSON.stringify(r403.body));
    assert.equal(r403.body.code, 'FORBIDDEN');
    const q403 = await post('/api/dev/query', { sql: 'SELECT * FROM users' }, { authorization: 'Bearer ' + makeJwt(), 'content-type': 'application/json' });
    assert.equal(q403.status, 403);

    // ④ 系统身份：status / meta / schema / stats / health 全通
    const st = await get('/api/dev/status');
    assert.equal(st.status, 200);
    assert.equal(st.body.backend, 'sqlite');
    assert.equal(st.body.sqlite, true);
    assert.equal(st.body.dbFile, DB);
    const meta = await get('/api/dev/meta');
    assert.equal(meta.status, 200);
    assert.ok(meta.body.meta.tables.some((x) => x.name === 'events'));
    assert.ok(meta.body.meta.sqliteVersion.length > 0);
    const schema = await get('/api/dev/schema');
    assert.equal(schema.status, 200);
    assert.ok(schema.body.schema.tables.some((x) => x.name === 'devices'));
    assert.ok(schema.body.schema.ddl.includes('CREATE TABLE IF NOT EXISTS events'));
    const stats = await get('/api/dev/stats');
    assert.equal(stats.status, 200);
    assert.equal(stats.body.stats.integrity, 'ok');
    const health = await get('/api/dev/health');
    assert.equal(health.status, 200);
    assert.equal(health.body.health.ok, true);

    // ⑤ 造两校数据，验证表浏览的租户过滤
    await srv.store.upsertSchool({ id: 'school-A', name: '甲校' });
    await srv.store.upsertSchool({ id: 'school-B', name: '乙校' });
    await srv.store.upsertDevice('school-A', 'c1', { id: 'dev-A1', name: 'A1', capabilities: { cam: true } });
    await srv.store.upsertDevice('school-B', 'c1', { id: 'dev-B1', name: 'B1' });
    await srv.store.appendEvent({ kind: 'dev:probe', schoolId: 'school-A', classId: 'c1', action: 'notify' });
    const all = await get('/api/dev/tables/devices');
    assert.equal(all.status, 200);
    assert.equal(all.body.total, 2);
    const onlyA = await get('/api/dev/tables/devices?schoolId=school-A');
    assert.equal(onlyA.body.total, 1, '租户过滤必须生效');
    assert.equal(onlyA.body.rows[0].id, 'dev-A1');
    assert.deepEqual(onlyA.body.rows[0].capabilities, { cam: true }, 'JSON 列必须还原成对象');
    assert.equal((await get('/api/dev/tables/no_such_table')).status, 400, '未知表必须拒绝');

    // ⑥ 只读 SQL：SELECT 通，7 类写/多语句全被拒，且库真的没被改
    const q = await post('/api/dev/query', { sql: 'SELECT id,name FROM schools ORDER BY id', params: [] });
    assert.equal(q.status, 200, JSON.stringify(q.body));
    assert.equal(q.body.rowCount, 3, 'tn_default + A + B');
    assert.deepEqual(q.body.columns, ['id', 'name']);
    const bads = [
      'INSERT INTO schools(id,name) VALUES(1,2)',
      'UPDATE schools SET name=1',
      'DELETE FROM schools',
      'DROP TABLE schools',
      'ATTACH DATABASE ":memory:" AS z',
      'PRAGMA writable_schema=ON',
      'SELECT 1; DROP TABLE schools',
      "SELECT load_extension('x')",
    ];
    for (const sql of bads) {
      const r = await post('/api/dev/query', { sql });
      assert.equal(r.status, 400, '必须拒绝：' + sql + ' -> ' + JSON.stringify(r.body));
      assert.equal(r.body.ok, false);
    }
    assert.equal((await get('/api/dev/tables/schools')).body.total, 3, '拒绝之后库未被改动');
    // 防写闸复位后主库仍可写
    await srv.store.upsertSchool({ id: 'school-C', name: '丙校' });

    // ⑦ 事件流水 + 分桶
    const ev = await get('/api/dev/events?limit=50');
    assert.equal(ev.status, 200);
    assert.ok(ev.body.events.some((e) => e.kind === 'dev:probe'));
    assert.ok(ev.body.byKind.some((k) => k.kind === 'dev:probe'));

    // ⑧ 热备份
    const bk = await post('/api/dev/backup', { dir: join(tmpdir(), 'stelarith_dev_bk_' + process.pid) });
    assert.equal(bk.status, 200, JSON.stringify(bk.body));
    assert.equal(bk.body.ok, true);
    assert.ok(bk.body.backup.sizeBytes > 0);
    assert.ok(existsSync(bk.body.backup.path));
    const bkList = await get('/api/dev/backups?dir=' + encodeURIComponent(join(tmpdir(), 'stelarith_dev_bk_' + process.pid)));
    assert.equal(bkList.status, 200);
    assert.ok(bkList.body.list.length >= 1);

    // ⑨ ★ 重启不丢：关掉服务、用同一个 dbFile 重开、回读磁盘行
    await srv.close(); srv.__closed = true;
    const srv2 = await build({ port: PORT + 1, host: '127.0.0.1' });
    try {
      assert.equal(srv2.store.kind(), 'sqlite');
      assert.equal((await srv2.store.listSchools()).length, 4, 'tn_default + A + B + C');
      assert.equal((await srv2.store.listDevices('school-A', null)).length, 1);
      assert.equal((await srv2.store.listEvents(50)).length >= 2, true, '事件重启后仍在');
      const again = await fetch('http://127.0.0.1:' + (PORT + 1) + '/api/dev/tables/devices', { headers: H });
      assert.equal((await again.json()).total, 2, 'HTTP 回读也必须是磁盘上的行');
    } finally { await srv2.close(); }
    srv = null;
  } finally { cleanup(); }
});