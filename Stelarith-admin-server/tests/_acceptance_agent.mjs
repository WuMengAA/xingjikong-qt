// 隔离验收专用：长期在线的「模拟被控端假设备」。
// 用现役 v1 信封 register 连 /ws/agent，之后每 5s 发 heartbeat 保活，
// 直到进程被 kill。供 _acceptance.py 在 L1 起、整个 L3 截图期间保持在线。
// 端口/令牌全部由 env 注入，不碰生产 8788。

import WebSocket from 'ws';

const WS = process.env.ACC_WS || 'ws://127.0.0.1:8871/ws/agent';
const UID = process.env.ACC_UID || 'class_demo_2028_01';
const TOKEN = process.env.ACC_AGENT_TOKEN || 'dev-admin-agent-token';

const ws = new WebSocket(WS);
ws.on('open', () => {
  ws.send(JSON.stringify({
    v: 1, type: 'register', id: '', ts: Date.now(),
    payload: {
      uid: UID, token: TOKEN, version: '0.6.69-alpha.1',
      caps: { screen: true }, name: '演示教室 · 1班', classCode: 'class-01',
      className: '1班', role: 'classroom', channel: 'alpha', schoolId: 'school-A',
    },
  }));
  setInterval(() => {
    if (ws.readyState === WebSocket.OPEN)
      ws.send(JSON.stringify({ v: 1, type: 'heartbeat', id: '', ts: Date.now(), payload: { uid: UID } }));
  }, 5000);
});
ws.on('message', (d) => { /* 收到 instruction 等下行：忽略，不崩即可 */ });
ws.on('close', () => process.exit(0));
ws.on('error', (e) => { console.error('[agent] ' + e.message); process.exit(1); });
