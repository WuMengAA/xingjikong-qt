// 班级创建申请 · PostgreSQL 真库集成测试（用户点名「psql 数据库存储数据」的实证）
// 跑法：
//   ADMIN_PG_DSN=postgres://postgres:postgres@127.0.0.1:5432/stelarith_ca_test node --test tests/class-apply-pg.test.mjs
// 没配 DSN 时本测试整组 skip（不假装跑过真库）。
//
// 为什么起整台服务而不是直接 new PgStore：要证明的是「HTTP → 鉴权 → 服务层 → PG」
// 这条**真链**能通，且回读到的确实是 PostgreSQL 行（不是内存里那份）。

import test from 'node:test';
import assert from 'node:assert/strict';

const DSN = process.env.ADMIN_PG_DSN || '';
const SCHOOL = 'ca_test_school';

// ⚠️ config.js 在模块求值期就读 env，必须**先设再动态 import**（ESM 静态 import 会被提升）。
process.env.ADMIN_PG_DSN = DSN;
process.env.ADMIN_STORE_STRICT = '1';  // 连不上真库就抛错拒绝启动，不许静默降级到内存

async function fetchJson(url, opts = {}) {
  const res = await fetch(url, opts);
  const body = await res.json();
  return { status: res.status, body };
}

test('PostgreSQL 真库：HTTP 全链 + 回读 PG 行', { skip: !DSN && '未配 ADMIN_PG_DSN，跳过真库测试' }, async () => {
  const { build } = await import('../src/server.js');
  const { CONFIG } = await import('../src/config.js');
  let srv;
  try {
    // 显式隔离端口：server.js 的 `port || CONFIG.PORT` 会把 0 回落到生产 8855，
    // 传 0 是「碰巧没撞上」，不是隔离。这里固定一个不与 8788/8855/18855 冲突的端口。
    srv = await build({ port: 18861, host: '127.0.0.1' });
    // ★ 关键断言：store 真是 postgresql，不是静默降级的 memory。
    assert.equal(srv.store.kind(), 'postgresql', 'ADMIN_STORE_STRICT=1 下必须是真 PG');
    const port = srv.httpServer.address().port;
    const base = 'http://127.0.0.1:' + port;
    const H = { authorization: 'Bearer ' + CONFIG.ADMIN_TOKEN, 'content-type': 'application/json' };
    const post = (path, body) => fetchJson(base + path, { method:'POST', headers:H, body: JSON.stringify(body || {}) });
    const get = (path) => fetchJson(base + path, { headers:H });

    // 隔离学校（FK 前提）
    await srv.store.upsertSchool({ id: SCHOOL, name: '集成测试校' });
    // 清掉本测试校的残留，保证可重复跑
    await srv.store.q('DELETE FROM class_applies WHERE school_id=$1', [SCHOOL]);
    await srv.store.q('DELETE FROM devices WHERE school_id=$1', [SCHOOL]);
    await srv.store.q('DELETE FROM classes WHERE school_id=$1', [SCHOOL]);

    // ① 录入字段字典（前端据此渲染）
    const fields = await get('/api/class-applies/fields?schoolId=' + SCHOOL);
    assert.equal(fields.status, 200);
    assert.equal(fields.body.data.fields.length, 9);

    // ② 提交创建申请 → 201
    const payload = { schoolShort:'xlzx', enrollYear:'2026', classNo:'08', stage:'senior',
      className:'高二 8 班', applicant:'吴老师', reason:'新装 8 台设备',
      clientRequestId:'req-pg-0001', schoolId:SCHOOL };
    const s1 = await post('/api/class-applies', payload);
    assert.equal(s1.status, 201, JSON.stringify(s1.body));
    assert.equal(s1.body.data.class_id, 'class_xlzx_2026_08');
    assert.equal(s1.body.data.status, 'pending');
    const applyId = s1.body.data.id;

    // ③ 同班号重复提交 = 409（RFC 7231 §6.5.8），回包带 classId
    const s2 = await post('/api/class-applies', { ...payload, clientRequestId:'req-pg-0002' });
    assert.equal(s2.status, 409);
    assert.equal(s2.body.code, 'CONFLICT');
    assert.equal(s2.body.classId, 'class_xlzx_2026_08');

    // ④ 同一幂等键 = 返回原申请，不新建（POST 非幂等业务补偿）
    //    且必须回 200 不是 201 —— 没新建资源却报 Created 是撒谎。
    const s3 = await post('/api/class-applies', payload);
    assert.equal(s3.status, 200, '幂等命中不许回 201 Created');
    assert.equal(s3.body.data.id, applyId);
    const list1 = await get('/api/class-applies?schoolId=' + SCHOOL);
    assert.equal(list1.body.data.total, 1);

    // ⑤ 字段不合规 = 422，逐格 errors
    const bad = await post('/api/class-applies', { ...payload, classNo:'8', clientRequestId:'req-pg-bad' });
    assert.equal(bad.status, 422);
    assert.ok(bad.body.errors.some((e) => e.field === 'classNo'));

    // ⑥ ★ 回读 PG：申请行真落库，字段是 jsonb
    const pgRow = await srv.store.one('SELECT * FROM class_applies WHERE school_id=$1 AND id=$2', [SCHOOL, applyId]);
    assert.ok(pgRow, 'class_applies 里必须有这一行');
    assert.equal(pgRow.status, 'pending');
    assert.equal(pgRow.class_id, 'class_xlzx_2026_08');
    assert.equal(pgRow.fields.className, '高二 8 班');

    // ⑦ 批准 → 班级真建到 classes 表
    const ap = await post('/api/class-applies/' + applyId + '/approve?schoolId=' + SCHOOL, {});
    assert.equal(ap.status, 200, JSON.stringify(ap.body));
    assert.equal(ap.body.data.class_created, true);
    const pgClass = await srv.store.one('SELECT * FROM classes WHERE school_id=$1 AND class_id=$2', [SCHOOL, 'class_xlzx_2026_08']);
    assert.ok(pgClass, '批准必须真的在 classes 建一行');
    assert.equal(pgClass.name, '高二 8 班');
    // 再批准 = 409
    assert.equal((await post('/api/class-applies/' + applyId + '/approve?schoolId=' + SCHOOL, {})).status, 409);

    // ⑧ 绑定：一台改绑、一台新登记 → devices 表 class_id 落地
    await srv.store.upsertDevice(SCHOOL, 'class_old', { id:'dev-pg-1', name:'旧设备' });
    const bd = await post('/api/class-applies/' + applyId + '/bind?schoolId=' + SCHOOL, { deviceUids:['dev-pg-1','dev-pg-2'] });
    assert.equal(bd.status, 200, JSON.stringify(bd.body));
    assert.equal(bd.body.data.devices[0].created, false);
    assert.equal(bd.body.data.devices[1].created, true);
    const pgDev1 = await srv.store.one('SELECT class_id FROM devices WHERE school_id=$1 AND id=$2', [SCHOOL,'dev-pg-1']);
    const pgDev2 = await srv.store.one('SELECT class_id,status FROM devices WHERE school_id=$1 AND id=$2', [SCHOOL,'dev-pg-2']);
    assert.equal(pgDev1.class_id, 'class_xlzx_2026_08');
    assert.equal(pgDev2.class_id, 'class_xlzx_2026_08');
    assert.equal(pgDev2.status, 'offline', '新登记设备不假装在线');

    // ⑨ 已创建绑定：下拉真源 + 再绑一台
    const cc = await get('/api/class-bind/classes?schoolId=' + SCHOOL);
    assert.equal(cc.status, 200);
    assert.equal(cc.body.data.rows[0].bound, 2);
    const be = await post('/api/class-bind/class_xlzx_2026_08/devices?schoolId=' + SCHOOL, { deviceUids:['dev-pg-3'] });
    assert.equal(be.status, 200, JSON.stringify(be.body));
    assert.equal((await get('/api/class-bind/classes?schoolId=' + SCHOOL)).body.data.rows[0].bound, 3);

    // ⑩ 驳回理由必填：另起一条 pending 申请 → 空理由 422
    const p2 = await post('/api/class-applies', { ...payload, classNo:'09', clientRequestId:'req-pg-0003' });
    assert.equal(p2.status, 201);
    const rj0 = await post('/api/class-applies/' + p2.body.data.id + '/reject?schoolId=' + SCHOOL, {});
    assert.equal(rj0.status, 422);
    const rj = await post('/api/class-applies/' + p2.body.data.id + '/reject?schoolId=' + SCHOOL, { reason:'材料不全' });
    assert.equal(rj.status, 200);
    const pgRj = await srv.store.one('SELECT status,review_note FROM class_applies WHERE school_id=$1 AND id=$2', [SCHOOL, p2.body.data.id]);
    assert.equal(pgRj.status, 'rejected');
    assert.equal(pgRj.review_note, '材料不全');

    // ⑪ 跨租户：B 校看不到 A 校申请
    const bList = await get('/api/class-applies?schoolId=other_school');
    assert.equal(bList.body.data.total, 0);
  } finally {
    if (srv) {
      // 清掉测试校数据，不污染库
      try {
        await srv.store.q('DELETE FROM class_applies WHERE school_id=$1', [SCHOOL]);
        await srv.store.q('DELETE FROM devices WHERE school_id=$1', [SCHOOL]);
        await srv.store.q('DELETE FROM classes WHERE school_id=$1', [SCHOOL]);
        await srv.store.q('DELETE FROM schools WHERE id=$1', [SCHOOL]);
      } catch {}
      await srv.close();
    }
  }
});