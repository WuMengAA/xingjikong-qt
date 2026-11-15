import test from 'node:test';
import assert from 'node:assert/strict';
import { tenantGuard } from '../src/rbac/tenant-guard.js';

const human = { uid: 'u1', tenantId: 'school-A', scopes: { 'class-01': ['*'] }, tenantBypass: false, mode: 'jwt' };
const system = { uid: null, tenantId: null, scopes: null, tenantBypass: true, mode: 'static' };
const none = { uid: null, tenantId: null, scopes: null, tenantBypass: false, mode: 'none' };

test('body 声明别的租户 -> 403 错误', () => {
  const e = tenantGuard({ identity: human, body: { schoolId: 'school-B' } });
  assert.ok(e);
  assert.equal(e.statusCode, 403);
});
test('school_id 别名同样拦', () => {
  const e = tenantGuard({ identity: human, body: { school_id: 'school-B' } });
  assert.ok(e && e.statusCode === 403);
});
test('同租户声明放行', () => {
  assert.equal(tenantGuard({ identity: human, body: { schoolId: 'school-A' } }), null);
});
test('没有 body / 空 schoolId 放行', () => {
  assert.equal(tenantGuard({ identity: human }), null);
  assert.equal(tenantGuard({ identity: human, body: { schoolId: '' } }), null);
});
test('系统身份放行（可跨租户建资源）', () => {
  assert.equal(tenantGuard({ identity: system, body: { schoolId: 'school-B' } }), null);
});
test('公开路径的 none 身份放行', () => {
  assert.equal(tenantGuard({ identity: none, body: { schoolId: 'school-B' } }), null);
});
