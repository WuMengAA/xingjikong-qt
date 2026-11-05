// 心跳维持（用户方案模块①「30 秒没收到 ping 直接断开，标记离线，并通知管理端」）
//
// 计时口径：
//   · 被控端每 HEARTBEAT_MS(10s) 发一条 `heartbeat` 文本 + WS 协议级 Ping（现役行为）。
//   · 服务端超过 HEARTBEAT_TIMEOUT_MS(30s) 没收到**任何**心跳/ping → 关 4000。
//   · 协议级 Ping 由 ws 库自动回 Pong，同时在 on('ping') 里刷新时间戳 —— 这样
//     中间设备（cloudflared / 防火墙）的 idle 回收也被算作"还活着"。
//   · 离线时 registry.removeAgent + state.setOnline(null) + 广播 device.offline。

import { CONFIG } from '../config.js';

export class HeartbeatMonitor {
  constructor({ registry, state, router, log = () => {} }) {
    this.registry = registry;
    this.state = state;
    this.router = router;
    this.log = log;
    this.timers = new Map();   // ws -> {last, interval}
  }
  /** 连接建立后调用（握手成功才算真正接入）。 */
  start(ws, uid) {
    const t = setInterval(() => {
      const rec = this.timers.get(ws);
      if (!rec) return;
      if (Date.now() - rec.last > CONFIG.HEARTBEAT_TIMEOUT_MS) {
        this.log(`[heartbeat] uid=${uid} 超时 ${CONFIG.HEARTBEAT_TIMEOUT_MS}ms，判定离线`);
        this.stop(ws, uid, 'timeout');
      }
    }, Math.min(CONFIG.SCHEDULER_TICK_MS, 1000));
    t.unref?.();
    this.timers.set(ws, { last: Date.now(), interval: t });
  }
  /** 任何入向活动都刷新（文本心跳 / ping / 任意业务消息）。 */
  touch(ws) { const r = this.timers.get(ws); if (r) r.last = Date.now(); }
  stop(ws, uid, reason = 'closed') {
    const r = this.timers.get(ws);
    if (r) { clearInterval(r.interval); this.timers.delete(ws); }
    const removed = this.registry.removeAgent(uid, ws);
    if (removed) {
      this.state?.setOnline(uid, null);
      if (this.router) this.router.broadcastOffline(uid, reason);
      this.log(`[heartbeat] uid=${uid} 已离线（${reason}）`);
    }
    try { if (reason === 'timeout') ws.close(4000, 'heartbeat timeout'); } catch { /* 已断 */ }
  }
  /** 上报心跳到状态层（供 /health 与 Redis 诊断）。 */
  async note(uid) {
    const at = Date.now();
    if (this.state) await this.state.setHeartbeat(uid, at);
    return at;
  }
  stopAll() { for (const [ws, r] of this.timers) { clearInterval(r.interval); this.timers.delete(ws); } }
}
