// 班级创建申请 · 单测（纯函数 + 内存服务 + 状态机 + HTTP 状态映射）
// 跑法：node tests/class-apply.test.mjs
import test from 'node:test';
import assert from 'node:assert/strict';
import { validateSubmission, validateBind, classIdOf, adminIdOf, gradeOf, fieldGuide, STAGES } from '../src/class-apply/fields.js';
import { transition, validateReject, filterByStatus, verdict, STATES } from '../src/class-apply/state.js';
import { ClassApplyService, httpStatusOf } from '../src/class-apply/service.js';
import { MemoryStore } from '../src/store/adapter.js';
import { resolveSchoolId } from '../src/rest/class-apply-routes.js';

const good = { schoolShort:'xlzx', enrollYear:'2028', classNo:'08', stage:'senior',
  className:'高二 8 班', applicant:'吴老师', reason:'新装 8 台设备', contact:'', clientRequestId:'req-2026-0001' };

test('字段字典：9 个字段，每个都带 label/rule/example，前端不另抄一份', () => {
  const g = fieldGuide();
  assert.equal(g.length, 9);
  for (const f of g) { assert.ok(f.label && f.rule && f.example !== undefined && f.hint); }
});

test('canonical 班级码：与 AGENTS §4 逐字一致', () => {
  assert.equal(classIdOf(good), 'class_xlzx_2028_08');
  assert.equal(adminIdOf(good), 'admin_xlzx_2028_08');
  assert.equal(classIdOf({ ...good, schoolShort: 'XLZX' }), '');  // 大写不合规，不猜
});

test('录入校验：合法样本通过；错字段带 field/code/message 三元组', () => {
  const v = validateSubmission(good);
  assert.equal(v.ok, true);
  const bad = validateSubmission({ ...good, classNo: '8', enrollYear: '28', className: '  ' });
  assert.equal(bad.ok, false);
  const f = new Set(bad.errors.map((e) => e.field));
  assert.ok(f.has('classNo') && f.has('enrollYear') && f.has('className'));
  for (const e of bad.errors) assert.ok(e.field && e.code && e.message);
});

test('年级：由届+学段算，算不出返回 0 不装成一年级', () => {
  assert.equal(gradeOf('senior','2028',new Date('2026-11-13T00:00:00Z')), 0); // 还没入学
  assert.equal(gradeOf('senior','2026',new Date('2026-11-13T00:00:00Z')), 1);
  assert.equal(gradeOf('senior','2024',new Date('2026-08-31T00:00:00Z')), 2); // 学年 9/1 切换前仍算高二
  assert.equal(gradeOf('senior','2024',new Date('2026-11-13T00:00:00Z')), 3); // 9/1 后升高三
  assert.equal(gradeOf('senior','2022',new Date('2026-11-13T00:00:00Z')), 0); // 真已毕业
  assert.equal(gradeOf('bogus','2026',new Date()), 0);
  assert.equal(STAGES.primary.grades, 6);
});

test('绑定校验：去重去空，空列表合法（只建班不绑设备）', () => {
  const r = validateBind({ deviceUids: ['u1','u2','u1','',null,'u3'] });
  assert.deepEqual(r.value.deviceUids, ['u1','u2','u3']);
  assert.equal(validateBind({ deviceUids: [] }).ok, true);
  assert.equal(validateBind({ deviceUids: 'u1' }).ok, false);
});

test('状态机：合法迁移 / 非法迁移 CONFLICT / approved 不许驳回', () => {
  assert.equal(transition('pending','approve').to, 'approved');
  assert.equal(transition('approved','bind').to, 'bound');
  assert.equal(transition('pending','reject').to, 'rejected');
  assert.equal(transition('approved','reject').code, 'CONFLICT');
  assert.equal(transition('bound','approve').code, 'CONFLICT');
  assert.equal(transition('bogus','approve').code, 'UNKNOWN_STATE');
  assert.equal(transition('pending','bogus').code, 'UNKNOWN_ACTION');
  assert.equal(STATES.length, 4);
});

test('驳回理由：必填，空白不算', () => {
  assert.equal(validateReject('').ok, false);
  assert.equal(validateReject('   ').code, 'REASON_REQUIRED');
  assert.equal(validateReject('材料不全').ok, true);
  assert.equal(validateReject('x'.repeat(201)).code, 'REASON_RANGE');
});

test('列表筛选与一页结论：空数据说「还没有」不写 0', () => {
  assert.equal(verdict([]), '还没有班级创建申请');
  assert.equal(filterByStatus([{status:'pending'},{status:'bound'}],'pending').length, 1);
  assert.equal(filterByStatus([{status:'pending'}],'bogus').length, 1); // 非法不过滤
  assert.match(verdict([{status:'pending'},{status:'approved'},{status:'bound'}]), /待审批.*已建班待绑定.*已绑定/);
});

test('HTTP 状态：409/422/404/403 分开，不许一律 200 或 500', () => {
  assert.equal(httpStatusOf('OK'), 200);
  assert.equal(httpStatusOf('CONFLICT'), 409);
  assert.equal(httpStatusOf('INVALID_FIELDS'), 422);
  assert.equal(httpStatusOf('REASON_REQUIRED'), 422);
  assert.equal(httpStatusOf('NOT_FOUND'), 404);
  assert.equal(httpStatusOf('FORBIDDEN'), 403);
});

test('schoolId 解析：人的身份强制用自己 tenantId，系统身份可显式指定', () => {
  assert.equal(resolveSchoolId({ identity:{tenantBypass:true,tenantId:null}, query:{schoolId:'school-A'}, body:{} }), 'school-A');
  assert.equal(resolveSchoolId({ identity:{tenantBypass:false,tenantId:'school-B'}, query:{schoolId:'school-A'}, body:{} }), 'school-B');
  assert.equal(resolveSchoolId({ identity:{tenantBypass:true}, query:{}, body:{} }), 'tn_default');
});

test('服务：提交 → 409 冲突 → 幂等键 → 批准建班 → 绑定 → 已创建绑定', async () => {
  const store = new MemoryStore();
  await store.upsertSchool({ id:'tn_default', name:'默认组织' });
  const svc = new ClassApplyService(store);
  const s1 = await svc.submit('tn_default', good, 'admin');
  assert.equal(s1.ok, true);
  assert.equal(s1.data.class_id, 'class_xlzx_2028_08');
  assert.equal(s1.data.status, 'pending');
  // 同班号再来一条 = 409，回包带 classId / existing
  const s2 = await svc.submit('tn_default', { ...good, clientRequestId:'' }, 'admin');
  assert.equal(s2.code, 'CONFLICT');
  assert.equal(s2.classId, 'class_xlzx_2028_08');
  // 同一幂等键 = 返回原申请，不新建
  const s3 = await svc.submit('tn_default', good, 'admin');
  assert.equal(s3.ok, true);
  assert.equal(s3.data.id, s1.data.id);
  assert.equal((await svc.list('tn_default')).data.total, 1);
  // 批准：班级真的建出来
  const a = await svc.approve('tn_default', s1.data.id, 'admin');
  assert.equal(a.ok, true);
  assert.equal(a.data.class_created, true);
  assert.ok(await store.getClass('tn_default','class_xlzx_2028_08'));
  // 再批准 = CONFLICT（不静默 no-op）
  assert.equal((await svc.approve('tn_default', s1.data.id, 'admin')).code, 'CONFLICT');
  // 绑定：两台设备（一台已存在→改绑，一台新登记）
  await store.upsertDevice('tn_default','class_other',{ id:'dev-1', name:'旧设备' });
  const b = await svc.bind('tn_default', s1.data.id, { deviceUids:['dev-1','dev-2'] }, 'admin');
  assert.equal(b.ok, true);
  assert.equal(b.data.devices.length, 2);
  assert.equal(b.data.devices[0].created, false);  // dev-1 是改绑
  assert.equal(b.data.devices[1].created, true);   // dev-2 新登记
  assert.equal((await store.getDevice('tn_default','class_xlzx_2028_08','dev-1')).id, 'dev-1');
  // 已创建绑定：下拉真源 + 再绑一台
  const cc = await svc.createdClasses('tn_default');
  assert.equal(cc.data.rows[0].bound, 2);
  const be = await svc.bindExisting('tn_default','class_xlzx_2028_08',{ deviceUids:['dev-3'] },'admin');
  assert.equal(be.ok, true);
  assert.equal((await svc.createdClasses('tn_default')).data.rows[0].bound, 3);
  // 不存在的班 = 404，不许悄悄建班
  assert.equal((await svc.bindExisting('tn_default','class_ghost',{deviceUids:['x']})).code, 'NOT_FOUND');
});

test('服务：驳回必须给理由；算不出的年级落库为 0 不装成 1', async () => {
  const store = new MemoryStore();
  await store.upsertSchool({ id:'tn_default', name:'默认组织' });
  const svc = new ClassApplyService(store);
  const future = { ...good, enrollYear:'2032', clientRequestId:'req-2032' };
  const s = await svc.submit('tn_default', future, 'admin');
  assert.equal(s.data.grade, 0);
  assert.equal((await svc.reject('tn_default', s.data.id, {}, 'admin')).code, 'REASON_REQUIRED');
  const r = await svc.reject('tn_default', s.data.id, { reason:'届数写错' }, 'admin');
  assert.equal(r.data.status, 'rejected');
  assert.equal(r.data.review_note, '届数写错');
});

test('跨租户：B 校看不到 A 校的申请，也不许绑到 A 校的班', async () => {
  const store = new MemoryStore();
  await store.upsertSchool({ id:'school-A', name:'甲校' });
  await store.upsertSchool({ id:'school-B', name:'乙校' });
  const svc = new ClassApplyService(store);
  await svc.submit('school-A', good, 'admin');
  assert.equal((await svc.list('school-B')).data.total, 0);
  assert.equal((await svc.get('school-B', (await svc.list('school-A')).data.rows[0].id)).code, 'NOT_FOUND');
});