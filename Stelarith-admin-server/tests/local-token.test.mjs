// 本地 API 网关短效令牌单测：短效 / 仅限单台设备 / 权限白名单
import test from 'node:test';
import assert from 'node:assert/strict';
import { mintLocalToken, verifyLocalToken, LOCAL_PERMS } from '../src/localgw/token.js';

test('签发→校验通过，载荷带 uid/权限/过期时间', async () => {
  const { token, payload } = await mintLocalToken({
    uid: 'd1', tenantId: 'school-A', classId: 'class-01',
    perms: ['device:view', 'device:command'],
  });
  assert.ok(token.includes('.'));
  assert.equal(payload.uid, 'd1');
  assert.equal(payload.tenantId, 'school-A');
  assert.ok(payload.exp > Date.now());
  const r = verifyLocalToken(token, { uid: 'd1', perm: 'device:command' });
  assert.equal(r.ok, true);
  assert.equal(r.payload.classId, 'class-01');
});

test('权限白名单：非本地控制权限被剔除（绝不签出跨班能力）', async () => {
  const { payload } = await mintLocalToken({
    uid: 'd1', perms: ['device:command', 'tenant:admin', 'class:all', 'island:notify'],
  });
  assert.deepEqual(payload.perms.sort(), ['device:command', 'island:notify']);
  assert.ok(!payload.perms.includes('tenant:admin'));
  for (const p of LOCAL_PERMS) assert.ok(typeof p === 'string');
});

test('令牌绑死单台设备：拿 d1 的令牌访问 d2 被拒', async () => {
  const { token } = await mintLocalToken({ uid: 'd1', perms: ['device:view'] });
  assert.equal(verifyLocalToken(token, { uid: 'd2' }).ok, false);
  assert.match(verifyLocalToken(token, { uid: 'd2' }).reason, /不是签给这台设备/);
});

test('缺权限被拒', async () => {
  const { token } = await mintLocalToken({ uid: 'd1', perms: ['device:view'] });
  assert.equal(verifyLocalToken(token, { uid: 'd1', perm: 'device:command' }).ok, false);
});

test('过期令牌被拒（短效是硬约束）', async () => {
  const { token } = await mintLocalToken({ uid: 'd1', ttlMs: -1 });
  // ttlMs<=0 走默认 TTL，故用 payload 手工造一条已过期的来验证 exp 分支
  const { CONFIG } = await import('../src/config.js');
  const { createHmac } = await import('node:crypto');
  const body = Buffer.from(JSON.stringify({ v: 1, uid: 'd1', perms: [], iat: 1, exp: Date.now() - 1000 })).toString('base64url');
  const sig = createHmac('sha256', CONFIG.LOCAL_TOKEN_SECRET).update(body).digest('base64url');
  const r = verifyLocalToken(`${body}.${sig}`, { uid: 'd1' });
  assert.equal(r.ok, false);
  assert.match(r.reason, /过期/);
  assert.equal(verifyLocalToken(token, { uid: 'd1' }).ok, true);   // 正常 TTL 仍有效
});

test('签名被篡改 / 形状不对 / 载荷坏都明确拒绝', async () => {
  const { token } = await mintLocalToken({ uid: 'd1' });
  assert.equal(verifyLocalToken(token.slice(0, -2) + 'xx').ok, false);
  assert.equal(verifyLocalToken('只有一个段').ok, false);
  assert.equal(verifyLocalToken('bm90anNvbg==.sig').ok, false);
});
