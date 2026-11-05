// 隔离验收 · L2 协议层断言（被 _acceptance.py 调用）
// 断言「现役被控端 register 后，新 admin 能看见设备 + 能下发指令」。
// 输出 PASS/FAIL 行由 Python 侧并入总账；exit 0 = 全过。

import WebSocket from 'ws';

const arg = (k, d) => {
  const i = process.argv.indexOf(k);
  return i >= 0 ? process.argv[i + 1] : d;
};
const BASE = arg('--base', 'http://127.0.0.1:8871');
const AGENT_TOKEN = arg('--agent-token', 'dev-admin-agent-token');
const ADMIN_TOKEN = arg('--admin-token', 'dev-admin-viewer-token');
const UID = arg('--uid', 'class_demo_2028_01');

const WS_ADMIN = BASE.replace(/^http/, 'ws') + '/ws/admin';
let PASS = 0, FAIL = 0;
const ok = (name, cond, extra = '') => {
  if (cond) { PASS += 1; console.log(`PASS  ${name}`); }
  else { FAIL += 1; console.log(`FAIL  ${name}  | ${extra}`); }
};
const envelope = (type, payload = {}, id = '') =>
  JSON.stringify({ v: 1, type, id, ts: Date.now(), payload });

function connect(url) {
  const ws = new WebSocket(url);
  const inbox = [];
  let cursor = 0;
  const waiters = [];
  ws.on('message', (d) => {
    const m = JSON.parse(d.toString('utf8'));
    inbox.push(m);
    for (const w of waiters.splice(0)) w(m);
  });
  return {
    ws,
    ready: new Promise((res, rej) => { ws.once('open', res); ws.once('error', rej); }),
    send: (o) => ws.send(typeof o === 'string' ? o : JSON.stringify(o)),
    next: (pred, timeout = 4000) => new Promise((resolve, reject) => {
      const start = cursor;
      const scan = () => {
        for (let i = start; i < inbox.length; i += 1)
          if (pred(inbox[i])) { cursor = i + 1; return inbox[i]; }
        return null;
      };
      const found = scan();
      if (found) return resolve(found);
      const t = setTimeout(() => { cleanup(); reject(new Error('超时')); }, timeout);
      const cb = () => { const hit = scan(); if (hit) { cleanup(); resolve(hit); } };
      const cleanup = () => { clearTimeout(t); const i = waiters.indexOf(cb); if (i >= 0) waiters.splice(i, 1); };
      waiters.push(cb);
    }),
    close: () => ws.close(),
  };
}

async function main() {
  // /health 的 gateway.agentList 必须含假设备（被控端 register 真接入）
  const health = await (await fetch(BASE + '/health')).json();
  const agents = health?.gateway?.agentList || [];
  ok('health.agentList 含假设备', agents.some((a) => a.uid === UID),
    `agents=${JSON.stringify(agents)}`);

  const admin = connect(WS_ADMIN);
  await admin.ready;
  admin.send(envelope('auth', { token: ADMIN_TOKEN }));
  const ready = await admin.next((m) => m.type === 'admin-ready');
  ok('管理端 auth 收 admin-ready', ready?.type === 'admin-ready');

  const dev = await admin.next((m) => m.type === 'devices');
  const list = dev?.payload?.devices || [];
  // ★ 核心：现役被控端 register 落 store 后，auth 推的初始设备表必须含它
  ok('初始 devices 表含假设备（register 落库）',
    list.some((d) => d.id === UID), `ids=${list.map((d) => d.id).join(',')}`);
  ok('设备行带 school_id/class_id 强隔离字段',
    list.some((d) => d.id === UID && d.school_id === 'school-A' && d.class_id === 'class-01'));

  // 订阅 + 指令回环（instruction-ack.sent>=1 ⇒ 路由层真的找到在线设备）
  admin.send(envelope('subscribe', { uid: UID }));
  const sub = await admin.next((m) => m.type === 'subscribed');
  ok('subscribe 成功', sub?.payload?.uid === UID);

  admin.send(envelope('instruction',
    { uid: UID, schoolId: 'school-A', classId: 'class-01', action: 'ping', params: {} }, 'acc-1'));
  const ack = await admin.next((m) => m.type === 'instruction-ack');
  ok('指令下发 instruction-ack.sent>=1', ack?.payload?.sent >= 1,
    `ack=${JSON.stringify(ack)}`);

  // REST 设备表同源（证明不是 WS 独有路径）。
  // ★ 隔离设计：静态令牌是系统身份（tenantBypass），schoolOf(req) 在无显式
  //   schoolId 时回落 tn_default，只列默认租户 —— 假设备注册在 school-A，
  //   所以不带 schoolId 查不到它是**强隔离的正确行为**，不是 bug。
  //   必须显式 ?schoolId=school-A 才列得出来；两条一起断言才算验到隔离。
  const hdr = { authorization: `Bearer ${ADMIN_TOKEN}` };
  const rSame = await (await fetch(BASE + '/api/devices?schoolId=school-A', { headers: hdr })).json();
  ok('REST /api/devices?schoolId=school-A 同源含假设备',
    (rSame.devices || []).some((d) => d.id === UID),
    `ids=${(rSame.devices || []).map((d) => d.id).join(',')}`);
  const rOther = await (await fetch(BASE + '/api/devices', { headers: hdr })).json();
  ok('REST 不带 schoolId 不跨租户泄漏假设备（默认租户口径）',
    !(rOther.devices || []).some((d) => d.id === UID),
    `ids=${(rOther.devices || []).map((d) => d.id).join(',')}`);

  admin.close();
  // ★ 不能硬 process.exit()：ws.close() 是异步的，libuv 在 handle 仍处于
  //   UV_HANDLE_CLOSING 时被进程退出打断会触发
  //   `Assertion failed: !(handle->flags & UV_HANDLE_CLOSING), src\win\async.c:76`
  //   → 0xC0000409 abort：断言明明全过却拿到非 0 退出码（假失败）。
  //   等 close 事件落地，再用 exitCode 让事件循环自然排空。
  await new Promise((res) => {
    if (admin.ws.readyState === WebSocket.CLOSED) return res();
    admin.ws.once('close', res);
    setTimeout(res, 1000);   // 兜底：即便 close 事件不来也不挂死
  });
  console.log(`\n[L2] ${PASS} 通过 / ${FAIL} 失败`);
  process.exitCode = FAIL ? 1 : 0;
}

main().catch((e) => { console.error('[L2] 异常：' + e.message); process.exitCode = 1; });
