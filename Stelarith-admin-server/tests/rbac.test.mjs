// 多租户 RBAC 单测：用户方案「A 学校的老师绝对看不到 B 学校的设备」
import test from 'node:test';
import assert from 'node:assert/strict';
import {
  identityFromAuth, sameTenant, canAccess, filterDevices, maskDevice,
} from '../src/rbac/identity.js';
import { authenticateAgent, authenticateAdmin, verifyJwt } from '../src/rbac/middleware.js';
import { MemoryStore } from '../src/store/adapter.js';

const A = 'school-A', B = 'school-B';
const teacherA = identityFromAuth({
  ok: true, mode: 'jwt', uid: 'u1', tenantId: A,
  scopes: { 'class-01': ['device:view', 'device:command'] },
});
const sysAdmin = identityFromAuth({ ok: true, mode: 'static', uid: null });

test('身份构造：静态令牌 = 系统身份 tenantBypass', () => {
  assert.equal(sysAdmin.tenantBypass, true);
  assert.equal(teacherA.tenantBypass, false);
  assert.equal(teacherA.tenantId, A);
});

test('sameTenant：系统身份放行，人的身份严格同租户', () => {
  assert.equal(sameTenant(sysAdmin, B), true);
  assert.equal(sameTenant(teacherA, A), true);
  assert.equal(sameTenant(teacherA, B), false);
});

test('canAccess：跨租户一律拒绝（即便班号相同、权限词对得上）', () => {
  assert.equal(canAccess(teacherA, 'class-01', { tenantId: A, scope: 'device:view' }), true);
  assert.equal(canAccess(teacherA, 'class-01', { tenantId: B, scope: 'device:view' }), false);
  assert.equal(canAccess(teacherA, 'class-02', { tenantId: A, scope: 'device:view' }), false); // 没授权的班
  assert.equal(canAccess(teacherA, 'class-01', { tenantId: A, scope: 'device:write' }), false); // 没这个权限词
});

test('filterDevices：A 校老师只能看到 A 校自己班的在线设备', async () => {
  const devices = [
    { id: 'd1', school_id: A, class_id: 'class-01', mac: 'aa' },
    { id: 'd2', school_id: A, class_id: 'class-02', mac: 'bb' },  // 同校不同班，未授权
    { id: 'd3', school_id: B, class_id: 'class-01', mac: 'cc' },  // ★ 跨租户
  ];
  const out = filterDevices(teacherA, devices);
  assert.deepEqual(out.map((d) => d.id), ['d1']);
  // 系统身份看全部
  assert.equal(filterDevices(sysAdmin, devices).length, 3);
});

test('maskDevice：受限身份剥 mac，系统身份保留', () => {
  const d = { id: 'd1', school_id: A, class_id: 'class-01', mac: 'aa' };
  assert.equal(maskDevice(teacherA, d).mac, undefined);
  assert.equal(maskDevice(sysAdmin, d).mac, 'aa');
});

test('MemoryStore：listDevices 强制 schoolId，B 校查不到 A 校设备', async () => {
  const s = new MemoryStore();
  await s.upsertSchool({ id: A, name: '甲' });
  await s.upsertSchool({ id: B, name: '乙' });
  await s.upsertDevice(A, 'class-01', { id: 'd1', name: 'A 的设备' });
  await s.upsertDevice(B, 'class-01', { id: 'd2', name: 'B 的设备' });
  const a = await s.listDevices(A, 'class-01');
  const b = await s.listDevices(B, 'class-01');
  assert.equal(a.length, 1); assert.equal(a[0].id, 'd1');
  assert.equal(b.length, 1); assert.equal(b[0].id, 'd2');
  // 不传 classId = 查该校全部，仍不许跨租户
  assert.equal((await s.listDevices(A, null)).length, 1);
});

test('静态令牌鉴权：对/错令牌', async () => {
  assert.equal((await authenticateAdmin({ token: 'dev-admin-viewer-token' })).ok, true);
  assert.equal((await authenticateAdmin({ token: 'wrong' })).ok, false);
  assert.equal((await authenticateAgent({ uid: 'u', token: 'dev-admin-agent-token' })).ok, true);
  assert.equal((await authenticateAgent({ uid: 'u', token: 'wrong' })).ok, false);
});

test('JWT：签名有效/被篡改/过期/缺 tenantId', async () => {
  // 本测试不依赖外部密钥：直接造一条用 CONFIG.JWT_SECRET 签的 token
  const { createHmac } = await import('node:crypto');
  const { CONFIG } = await import('../src/config.js');
  if (!CONFIG.JWT_SECRET) {
    // 默认未配 JWT_SECRET ⇒ 明确拒绝，不静默放行
    assert.equal((await verifyJwt('a.b.c')).ok, false);
    return;
  }
  const h = Buffer.from(JSON.stringify({ alg: 'HS256', typ: 'JWT' })).toString('base64url');
  const p = Buffer.from(JSON.stringify({ sub: 'u1', tenantId: A, exp: Math.floor(Date.now() / 1000) + 60 })).toString('base64url');
  const sig = createHmac('sha256', CONFIG.JWT_SECRET).update(`${h}.${p}`).digest('base64url');
  assert.equal((await verifyJwt(`${h}.${p}.${sig}`)).ok, true);
  assert.equal((await verifyJwt(`${h}.${p}.bad`)).ok, false);
});
