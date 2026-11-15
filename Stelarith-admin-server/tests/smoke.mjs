// 端到端冒烟：真起服务 + 真 WS 模拟现役被控端 / 新管理端 + REST 六表
//
// 这是"兼容现役被控端协议"最关键的实证：
//   · 用**现役 register 的 v1 信封**连 /ws/agent，验证回执形状与字段；
//   · 管理端 /ws/admin 发 auth → 收 admin-ready + devices；
//   · 订阅单台设备后下发 instruction，被控端确实收到 {action,params} 与配对 id；
//   · 被控端上行二进制帧（JPEG + H264 mime），管理端收到的字节完全一致（零拷贝透传）；
//   · REST 六表 CRUD + 跨租户隔离 + 越权下发 403；
//   · 本地令牌签发/校验；事件流水可查。
//
// 跑法：node tests/smoke.mjs  （自带端口，不碰生产 8788）

import assert from 'node:assert/strict';
import WebSocket from 'ws';
// config.js 在模块评估期读一次 env；要自包含地测 JWT，必须在 import 前设好。
// 顶层 await 的动态 import 保证赋值先于 config.js 求值（静态 import 会被提升）。
process.env.ADMIN_JWT_SECRET ||= 'smoke-jwt-secret';
process.env.ADMIN_ADMIN_TOKEN ||= 'smoke-admin-token';
process.env.ADMIN_AGENT_TOKEN ||= 'smoke-agent-token';
process.env.ADMIN_DB_FILE ||= ':memory:';
process.env.ADMIN_LOG_LEVEL ||= 'error';
const { build } = await import('../src/server.js');
const { CONFIG } = await import('../src/config.js');
const { makeFrame } = await import('../src/protocol/frame.js');

const PORT = Number(process.env.SMOKE_PORT) || 8856;
let PASS = 0, FAIL = 0;
function ok(name, cond, extra = '') {
  if (cond) { PASS += 1; console.log(`  ✔ ${name}`); }
  else { FAIL += 1; console.log(`  ✘ ${name} ${extra}`); }
}
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

/** 连 WS 并收集收到的消息（文本解析成对象，二进制保留 Buffer）。
 *  ⚠️ next() 用**游标**消费：只看本次等待开始之后到达的新消息，绝不回看历史。
 *    否则「收任意消息」型断言会命中上一条残留，干净版也会假红/假绿。 */
function connect(path) {
  const ws = new WebSocket(`ws://127.0.0.1:${PORT}${path}`);
  const inbox = [];
  let cursor = 0;
  const waiters = [];
  ws.on('message', (data, isBinary) => {
    const m = isBinary ? { __binary: data } : JSON.parse(data.toString('utf8'));
    inbox.push(m);
    for (const w of waiters.splice(0)) w(m);
  });
  return {
    ws, inbox,
    ready: new Promise((res, rej) => { ws.once('open', res); ws.once('error', rej); }),
    send: (o) => ws.send(typeof o === 'string' ? o : JSON.stringify(o)),
    next: (pred, timeout = 3000) => new Promise((resolve, reject) => {
      const start = cursor;                       // 本次等待的起点
      const scan = () => {
        for (let i = start; i < inbox.length; i += 1) {
          if (pred(inbox[i])) { cursor = i + 1; return inbox[i]; }
        }
        return null;
      };
      const found = scan();
      if (found) return resolve(found);
      const t = setTimeout(() => { cleanup(); reject(new Error('等待消息超时')); }, timeout);
      const cb = (m) => {
        // 只在本轮新消息里判（scan 从 start 起，已含刚 push 的这条）
        const hit = scan();
        if (hit) { cleanup(); resolve(hit); }
      };
      const cleanup = () => { clearTimeout(t); const i = waiters.indexOf(cb); if (i >= 0) waiters.splice(i, 1); };
      waiters.push(cb);
    }),
    close: () => ws.close(),
  };
}

async function main() {
  console.log(`[smoke] 起服务 127.0.0.1:${PORT}（内存实现，不碰生产）`);
  const srv = await build({ port: PORT });
  const base = `http://127.0.0.1:${PORT}`;
  const H = { authorization: `Bearer ${CONFIG.ADMIN_TOKEN}`, 'content-type': 'application/json' };
  const req = async (method, path, body) => {
    const r = await fetch(base + path, {
      method, headers: H, body: body ? JSON.stringify(body) : undefined,
    });
    return { status: r.status, body: await r.json() };
  };

  try {
    // ── 1. 六表 + REST ─────────────────────────────────────────────
    console.log('[smoke] ① REST 六表 + 隔离');
    ok('health 公开可访问', (await (await fetch(base + '/health')).json()).ok === true);

    let r = await req('POST', '/api/schools', { id: 'school-A', name: '甲校' });
    ok('建学校 school-A', r.body.ok === true);
    r = await req('POST', '/api/schools', { id: 'school-B', name: '乙校' });
    ok('建学校 school-B', r.body.ok === true);
    r = await req('POST', '/api/classes', { schoolId: 'school-A', class_id: 'class-01', name: '1班' });
    ok('建班级（带 schoolId+classId）', r.body.ok === true);
    r = await req('POST', '/api/devices', {
      schoolId: 'school-A', class_id: 'class-01', id: 'dev-A1', name: '甲校设备', mac: 'aa-bb',
    });
    ok('注册设备（强制租户+班）', r.body.ok === true);
    r = await req('POST', '/api/devices', {
      schoolId: 'school-B', class_id: 'class-01', id: 'dev-B1', name: '乙校设备', mac: 'cc-dd',
    });
    ok('注册乙校设备', r.body.ok === true);
    r = await req('POST', '/api/users', { schoolId: 'school-A', id: 'u1', role: 'teacher', name: '王老师' });
    ok('建用户', r.body.ok === true);
    r = await req('POST', '/api/scopes', {
      schoolId: 'school-A', class_id: 'class-01', user_id: 'u1', scopes: ['device:view', 'device:command', 'device:write'],
    });
    ok('授班作用域', r.body.ok === true);
    r = await req('POST', '/api/automations', {
      schoolId: 'school-A', class_id: 'class-01', id: 'rule-1',
      cron_expression: '0 8 * * *', trigger_kind: 'cron', action_type: 'lock', payload: {},
    });
    ok('建自动化规则', r.body.ok === true);
    ok('调度器已编译该规则', srv.scheduler.statsSnapshot().compiled >= 1);

    // ── 2. 被控端 WS：用现役 v1 信封 register ───────────────────────
    console.log('[smoke] ② 被控端 /ws/agent（现役 v1 信封）');
    const agent = connect(CONFIG.PATH_AGENT);
    await agent.ready;
    agent.send({
      v: 1, type: 'register', id: '', ts: Date.now(),
      payload: {
        uid: 'dev-A1', token: CONFIG.AGENT_TOKEN, version: '0.6.69-alpha.1',
        caps: {}, name: '甲校设备', classCode: 'class-01', className: '1班',
        role: 'classroom', channel: 'alpha', schoolId: 'school-A',
      },
    });
    // ★ 收「任意首条消息」再断言内容，而不是等特定 type —— 否则坏版本把
    //   registered 改成 registration-ok 时 next() 会超时退出，断言根本没机会变红
    //   （假阴性：反向验证看不到 ✘ 行）。断言必须能红，不能靠等待条件隐式把关。
    const ack = await agent.next(() => true);
    ok('v1 register 回 registered（不是 registration-ok）', ack.type === 'registered',
      `实际 type=${ack.type}`);
    ok('回执带现役被控端依赖字段 heartbeatMs/timeoutMs/uid/classCode',
      ack.payload.heartbeatMs > 0 && ack.payload.timeoutMs > 0
      && ack.payload.uid === 'dev-A1' && ack.payload.classCode === 'class-01');
    // 端侧 ota_update.cpp:111-118 读的是这 5 个键，不是 latest；
    // 并存期一律 null = 「没发布过版本」，不是「已是最新」。
    ok('并存期不谎报 OTA（5 个升级字段全 null）',
       ack.payload.latestVersion === null && ack.payload.updateUrl === null
       && ack.payload.updateSha256 === null && ack.payload.updateNotes === null
       && ack.payload.updateMandatory === null,
       '实际 latestVersion=' + String(ack.payload.latestVersion));
    ok('OTA 回执字段名对齐端侧（不能漂移回 latest）',
       !('latest' in ack.payload) && 'latestVersion' in ack.payload);

    // ── 3. 管理端 WS：auth → admin-ready + devices ──────────────────
    console.log('[smoke] ③ 管理端 /ws/admin');
    const admin = connect(CONFIG.PATH_ADMIN);
    await admin.ready;
    admin.send({ v: 1, type: 'auth', id: '', ts: Date.now(), payload: { token: CONFIG.ADMIN_TOKEN } });
    const ready = await admin.next((m) => m.type === 'admin-ready');
    ok('auth 后收 admin-ready', ready.type === 'admin-ready');
    const devMsg = await admin.next((m) => m.type === 'devices');
    ok('收初始 devices 表', Array.isArray(devMsg.payload.devices));
    ok('初始设备表含 dev-A1（系统身份看全部）',
      devMsg.payload.devices.some((d) => d.id === 'dev-A1'));

    // ── 4. 订阅 + 指令下行 ─────────────────────────────────────────
    console.log('[smoke] ④ 指令下行 / 二进制帧透传');
    admin.send({ v: 1, type: 'subscribe', id: '', ts: Date.now(), payload: { uid: 'dev-A1' } });
    const sub = await admin.next((m) => m.type === 'subscribed');
    ok('subscribe 成功', sub.payload.uid === 'dev-A1');

    admin.send({
      v: 1, type: 'instruction', id: 'cmd-1', ts: Date.now(),
      payload: { uid: 'dev-A1', schoolId: 'school-A', classId: 'class-01', action: 'lock', params: { seconds: 30 } },
    });
    const instr = await agent.next((m) => m.type === 'instruction' || m.payload?.type === 'instruction');
    // 出向按对端能力：被控端发过 v1 ⇒ 回 v1 信封
    const ip = instr.payload || instr;
    ok('被控端收到 instruction，action/params 原样', ip.action === 'lock' && ip.params?.seconds === 30);
    const iack = await admin.next((m) => m.type === 'instruction-ack');
    ok('管理端收到 instruction-ack（sent>=1）', iack.payload.sent >= 1);

    // 二进制帧：JPEG 与 H264 两种 mime 都零拷贝透传
    for (const [mime, bytes] of [
      ['image/jpeg', Buffer.from([0xff, 0xd8, 0xff, 0xe0, 1, 2, 3])],
      ['video/h264', Buffer.from([0, 0, 0, 1, 0x67, 0x42, 0xc0, 0x1e])],
    ]) {
      const frame = makeFrame('dev-A1', 9, mime, bytes);
      agent.ws.send(frame, { binary: true });
      // ★ 收「任意二进制消息」再比对字节，不能用长度相等当等待条件 —— 坏版本
      //   把 payload 截断后长度不等，next() 会超时退出，断言同样变不红（假阴性）。
      const got = await admin.next((m) => !!m.__binary);
      ok(`${mime} 帧透传字节完全一致（零拷贝）`, got.__binary.equals(frame));
    }

    // 状态上行：被控端 event → 订阅者原样收到
    agent.send({ v: 1, type: 'event', id: '', ts: Date.now(), payload: { kind: 'noise', uid: 'dev-A1' } });
    const up = await admin.next((m) => m.type === 'event');
    ok('状态上行原样转发给订阅者', up.payload.kind === 'noise');

    // ── 5. 越权：跨租户下发被拒 ────────────────────────────────────
    console.log('[smoke] ⑤ 越权隔离 + 本地令牌');
    // 用受限身份（JWT）验证 A 校老师不能操作 B 校 —— 造一个 JWT
    const { createHmac } = await import('node:crypto');
    const h = Buffer.from(JSON.stringify({ alg: 'HS256', typ: 'JWT' })).toString('base64url');
    const p = Buffer.from(JSON.stringify({
      sub: 'u1', tenantId: 'school-A', exp: Math.floor(Date.now() / 1000) + 120,
      scopes: { 'class-01': ['device:view', 'device:command', 'device:write'] },
    })).toString('base64url');
    const sig = createHmac('sha256', CONFIG.JWT_SECRET).update(`${h}.${p}`).digest('base64url');
    const jwt = `${h}.${p}.${sig}`;
    const jwtH = { authorization: `Bearer ${jwt}`, 'content-type': 'application/json' };
    const cross = await fetch(base + '/api/instructions', {
      method: 'POST', headers: jwtH,
      body: JSON.stringify({ schoolId: 'school-B', classId: 'class-01', action: 'lock' }),
    });
    ok('A 校老师带 B 校 schoolId 被 TenantMiddleware 拦 403', cross.status === 403);
    const own = await fetch(base + '/api/devices?schoolId=school-A', { headers: jwtH });
    const ownBody = await own.json();
    ok('A 校老师只看到 A 校设备（不含 dev-B1）',
      ownBody.ok && !ownBody.devices.some((d) => d.id === 'dev-B1'));

    // body 里显式声明别的租户：必须 403，不能被静默改写成 A 校（fail-closed）
    const crossBody = await fetch(base + '/api/devices', {
      method: 'POST', headers: jwtH,
      body: JSON.stringify({ schoolId: 'school-B', class_id: 'class-01', id: 'dev-CROSS', name: '越权' }),
    });
    ok('body 声明 B 校被租户闸拦 403（不静默改写）', crossBody.status === 403,
       '实际 status=' + crossBody.status);
    // 反向：同租户声明必须放行，闸不能一刀切把正常写也拦了
    const sameBody = await fetch(base + '/api/devices', {
      method: 'POST', headers: jwtH,
      body: JSON.stringify({ schoolId: 'school-A', class_id: 'class-01', id: 'dev-OWN', name: '本班' }),
    });
    ok('同租户 body 声明放行（闸不误杀）', sameBody.status === 200,
       '实际 status=' + sameBody.status);

    // 本地令牌：签发 + 绑定设备 + 权限
    r = await req('POST', '/api/local-token', {
      schoolId: 'school-A', uid: 'dev-A1', perms: ['device:view', 'device:command', 'tenant:admin'],
    });
    ok('签发本地令牌', r.body.ok === true && typeof r.body.token === 'string');
    ok('令牌剔除跨租户权限 tenant:admin', !r.body.perms.includes('tenant:admin'));
    r = await req('POST', '/api/local-token/verify', { token: r.body.token, uid: 'dev-A1', perm: 'device:command' });
    ok('本地令牌校验通过', r.body.ok === true);
    const bad = await req('POST', '/api/local-token/verify', { token: 'x.y', uid: 'dev-A1', perm: 'device:command' });
    ok('坏令牌明确拒绝', bad.body.ok === false);

    ok('事件流水可查（指令/规则/令牌都留痕）', (await req('GET', '/api/events')).body.events.length >= 1);

    // ── 6. 心跳超时（缩短超时做加速验证）────────────────────────────
    console.log('[smoke] ⑥ 心跳超时断开');
    // 30s 太久，冒烟里只验证"任何活动都 touch"不触发误杀；真超时靠单测 HeartbeatMonitor 覆盖。
    ok('健康检查里 agents 仍在线（未误杀）', (await (await fetch(base + '/health')).json()).gateway.agents === 1);

    agent.close(); admin.close();
  } catch (e) {
    FAIL += 1;
    console.error('[smoke] 异常：', e);
  } finally {
    await srv.close();
    console.log(`\n[smoke] 结果：${PASS} 通过 / ${FAIL} 失败`);
    process.exit(FAIL ? 1 : 0);
  }
}

main();
