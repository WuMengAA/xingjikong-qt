// store/index.js + SqliteStore 单元测试（纯函数层，不真起服务）。
// 覆盖：测试隔离判据、默认库路径、Redis 下审计事件委托、SQLite 契约往返。
import test from 'node:test';
import assert from 'node:assert/strict';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { unlinkSync } from 'node:fs';
import {
  defaultDbDir, defaultBackupDir, delegateEventMethods,
} from '../src/store/index.js';
import { SqliteStore, DEV_TABLES } from '../src/store/sqlite-adapter.js';

test('默认库目录落在 admin-server/data，备份目录是其子目录', () => {
  const norm = (s) => s.split(String.fromCharCode(92)).join('/');
  assert.ok(norm(defaultDbDir()).endsWith('Stelarith-admin-server/data'));
  assert.ok(norm(defaultBackupDir()).endsWith('Stelarith-admin-server/data/backups'));
});

test('delegateEventMethods：Redis 接管实时态后，审计仍委托给真库（本批抓到的真洞）', async () => {
  const real = { events: [], async appendEvent(e) { this.events.push(e); return e; }, async listEvents(n) { return this.events.slice(-n); } };
  const redis = { kind: () => 'redis', async setOnline() {}, async isTokenBlacklisted() { return false; } };
  assert.equal(typeof redis.appendEvent, 'undefined', '前置：RedisState 本来没有事件方法');
  const out = delegateEventMethods(redis, real);
  assert.equal(out, redis, '就地补齐，返回同一引用');
  await redis.appendEvent({ kind: 'instruction', id: 'x' });
  assert.equal(real.events.length, 1, '事件必须落到真库而不是丢在 Redis');
  assert.equal((await redis.listEvents(10))[0].id, 'x');
  assert.equal(redis.kind(), 'redis', '实时态方法不受影响');
  assert.equal(await redis.isTokenBlacklisted('t'), false);
});

test('delegateEventMethods：同一对象/无事件方法的 store 一律不动', () => {
  const s = { a: 1 };
  assert.equal(delegateEventMethods(s, s), s);
  const redis = { setOnline() {} };
  const noEvents = { kind: () => 'pg' };
  assert.equal(delegateEventMethods(redis, noEvents), redis);
  assert.equal(typeof redis.appendEvent, 'undefined');
});

test('DEV_TABLES 白名单：9 张表，租户列声明正确', () => {
  assert.equal(Object.keys(DEV_TABLES).length, 9);
  assert.equal(DEV_TABLES.schools.tenant, 'id');
  assert.equal(DEV_TABLES.devices.tenant, 'school_id');
  assert.equal(DEV_TABLES.devices.class, 'class_id');
  assert.equal(DEV_TABLES.schema_meta.tenant, null);
});

test('SqliteStore：:memory: 全契约往返 + JSON 形状还原 + 租户隔离', async () => {
  const s = new SqliteStore(':memory:'); await s.init();
  assert.equal(s.kind(), 'sqlite');
  await s.upsertSchool({ id: 'A', name: '甲' });
  await s.upsertSchool({ id: 'B', name: '乙' });
  await s.upsertClass('A', { class_id: 'c1', name: '1班' });
  await s.upsertDevice('A', 'c1', { id: 'd1', capabilities: { cam: true } });
  await s.upsertDevice('B', 'c1', { id: 'd2' });
  assert.equal((await s.listDevices('A', null)).length, 1);
  assert.equal((await s.listDevices('B', null)).length, 1);
  assert.equal((await s.getDevice('A', 'c1', 'd2')), null, '跨租户查不到');
  assert.deepEqual((await s.listDevices('A', 'c1'))[0].capabilities, { cam: true });
  await s.upsertScope('A', 'c1', { user_id: 'u1', scopes: ['device:view'] });
  assert.deepEqual((await s.listScopes('A', 'c1', 'u1'))[0].scopes, ['device:view']);
  await s.upsertAutomation('A', 'c1', { id: 'r1', action_type: 'notify', condition: { n: 8 }, enabled: false });
  const auto = (await s.listAutomations('A', 'c1'))[0];
  assert.equal(auto.enabled, false);
  assert.equal(typeof auto.enabled, 'boolean');
  assert.deepEqual(auto.condition, { n: 8 });
  s.close();
});

test('devQuery：只读白名单 + 四道闸（写/多语句/副作用函数全拒，之后主库仍可写）', async () => {
  const s = new SqliteStore(':memory:'); await s.init();
  await s.upsertSchool({ id: 'A', name: '甲' });
  assert.deepEqual(s.devQuery('SELECT id FROM schools').rows, [{ id: 'A' }]);
  const bad = [
    'INSERT INTO schools VALUES(1,2)', 'UPDATE schools SET name=1', 'DELETE FROM schools',
    'DROP TABLE schools', 'ATTACH DATABASE ":memory:" AS z', 'PRAGMA writable_schema=ON',
    'SELECT 1; DROP TABLE schools', 'SELECT load_extension(1)', 'CREATE TABLE x(y)',
  ];
  for (const sql of bad) assert.throws(() => s.devQuery(sql), undefined, '必须拒绝：' + sql);
  await s.upsertSchool({ id: 'B', name: '乙' });   // query_only 已复位
  assert.equal((await s.listSchools()).length, 2);
  s.close();
});

test('devQuery 行数上限截断，devTable 未知表拒绝', async () => {
  const s = new SqliteStore(':memory:'); await s.init();
  for (let i = 0; i < 30; i++) await s.upsertSchool({ id: 'S' + i, name: 'N' });
  const r = s.devQuery('SELECT * FROM schools', [], 10);
  assert.equal(r.rowCount, 10);
  assert.equal(r.truncated, true);
  assert.equal(r.total, 30);
  assert.throws(() => s.devTable('sqlite_master'), /未知表/);
  assert.throws(() => s.count('__evil'), /未知表/);
  s.close();
});
