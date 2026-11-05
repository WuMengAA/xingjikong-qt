// 消息路由总线（用户方案模块②「只做快递员，不替前端做业务判断」）
//
// 三条路：
//   ① 指令下行  admin → agent：`instruction` 消息（现役被控端 main.cpp:2893 认这个 type，
//      payload = {action, params}，id 用于回执配对）。按 (school_id, class_id) 定位设备；
//      批量则遍历该班所有在线连接。**越权在这里再查一次**（不信任网关已鉴权）。
//   ② 状态上行  agent → admin：`heartbeat / event / receipt / noise_* / terminal_* / feedback`
//      等原样转发给「订阅了这台设备」的管理端；不做业务判断、不改内容。
//   ③ 二进制帧  agent → admin：**不解析 payload**，只按帧头 uid 找到订阅者，
//      把同一个 Buffer 引用 send 出去（零拷贝）。未来 mime 换成 H264 也不用改本文件。
//
// ⚠️ 订阅关系：admin 连接上可发 `subscribe` 指定 uid；未订阅者不收帧（防越权画面）。

import { snd, sndErr } from '../gateway/auth.js';
import { canAccess } from '../rbac/identity.js';
import { parseFrame, relayFrame } from '../protocol/frame.js';
import { CONFIG } from '../config.js';

/** 上行状态类消息白名单（原样转发，不解释）。 */
const UPLINK_TYPES = new Set([
  'event', 'receipt', 'heartbeat', 'noise_alert', 'noise_incident', 'noise_sample',
  'song_request', 'terminal_closed', 'terminal_data', 'terminal_exit', 'terminal_opened',
  'feedback', 'blessing', 'frame', 'log', 'status',
]);

export class MessageRouter {
  constructor({ registry, store, state, log = () => {} }) {
    this.registry = registry;
    this.store = store;
    this.state = state;
    this.log = log;
    this.subscriptions = new Map();   // uid -> Set<ws>  （哪些管理端在看这台）
    this.pending = new Map();         // instructionId -> {uid, action, at}（补发/审计用）
    this.stats = { downlink: 0, uplink: 0, frames: 0, forbidden: 0 };
  }

  // ── 订阅 ────────────────────────────────────────────────────────────
  subscribe(ws, uid, ident) {
    const rec = this.registry.getAgent(uid);
    if (!rec) return false;
    // 订阅也过权限：A 校老师不能订阅 B 校设备
    if (!canAccess(ident, rec.classId, { tenantId: rec.schoolId, scope: 'device:view' })) {
      this.stats.forbidden += 1;
      sndErr(ws, 'FORBIDDEN', '这台设备不在你的作用域内');
      return false;
    }
    if (!this.subscriptions.has(uid)) this.subscriptions.set(uid, new Set());
    this.subscriptions.get(uid).add(ws);
    snd(ws, 'subscribed', { uid });
    return true;
  }
  unsubscribe(ws, uid) {
    const s = this.subscriptions.get(uid);
    if (s) { s.delete(ws); if (!s.size) this.subscriptions.delete(uid); }
  }
  dropAdmin(ws) {
    for (const [uid, set] of this.subscriptions) {
      set.delete(ws);
      if (!set.size) this.subscriptions.delete(uid);
    }
  }
  subscribers(uid) { return this.subscriptions.get(uid) || new Set(); }

  // ── ① 指令下行 ──────────────────────────────────────────────────────
  /**
   * @param {object} ident  管理端身份
   * @param {{uid?:string, schoolId:string, classId:string, action:string, params:object, id?:string}} cmd
   * @returns {{ok:boolean, sent:number, reason?:string}}
   */
  async sendInstruction(ident, cmd) {
    const schoolId = String(cmd.schoolId || ident.tenantId || 'tn_default');
    const classId = String(cmd.classId || '');
    const targets = cmd.uid
      ? [this.registry.getAgent(cmd.uid)].filter(Boolean)
      : this.registry.listAgents({ schoolId, classId });

    // ★ 越权二次检查：即便网关鉴过权，路由层仍按 (school_id, class_id) 独立判一次。
    if (!canAccess(ident, classId, { tenantId: schoolId, scope: 'device:command' })) {
      this.stats.forbidden += 1;
      return { ok: false, sent: 0, reason: '越权：目标班不在你的作用域内' };
    }
    if (!targets.length) return { ok: false, sent: 0, reason: '该班没有在线设备' };

    const id = cmd.id || `i-${Date.now()}-${Math.random().toString(36).slice(2, 8)}`;
    let sent = 0;
    for (const rec of targets) {
      // 单台定向时也要保证这台设备真的属于该租户/班
      if (cmd.uid && (rec.schoolId !== schoolId || (classId && rec.classId !== classId))) continue;
      const ok = snd(rec.ws, 'instruction', {
        action: String(cmd.action || ''), params: cmd.params || {},
      }, id);
      if (ok) {
        sent += 1;
        this.pending.set(id, { uid: rec.uid, action: cmd.action, at: Date.now(), schoolId, classId });
      }
    }
    this.stats.downlink += sent;
    this.log(`[router] 下行 ${cmd.action} → ${sent} 台（school=${schoolId} class=${classId} id=${id}）`);
    if (this.state) await this.state.appendEvent({ kind: 'instruction', id, action: cmd.action, sent, schoolId, classId });
    return { ok: sent > 0, sent, id };
  }

  // ── ② 状态上行 ──────────────────────────────────────────────────────
  /** 被控端文本消息（已 parse）：原样转发给订阅者 + 心跳/回执记账。 */
  forwardUplink(rec, p) {
    if (!UPLINK_TYPES.has(p.type)) return 0;
    const subs = this.subscribers(rec.uid);
    if (!subs.size) return 0;
    // ★ 原样：不重组 payload，不改字段。id/ts 保持被控端给的。
    const out = JSON.stringify(p.legacy
      ? { type: p.type, id: p.id, ts: p.ts, ...p.payload }
      : { v: 1, type: p.type, id: p.id, ts: p.ts, payload: p.payload });
    let n = 0;
    for (const ws of subs) {
      if (ws.readyState !== 1) continue;
      try { ws.send(out); n += 1; } catch { /* 单条连接坏了不影响其他 */ }
    }
    this.stats.uplink += n;
    // 回执到了就摘掉 pending（补发语义由现役云端 store.js 负责，这里只记账）
    if (p.type === 'receipt' && p.id) this.pending.delete(p.id);
    return n;
  }

  // ── ③ 二进制帧：不解析、直接透传 ───────────────────────────────────
  /** @returns {number} 送达的管理端连接数 */
  relayBinary(rec, data) {
    const parsed = parseFrame(data);
    if (!parsed.ok) { this.log(`[router] 丢弃坏帧 uid=${rec.uid}: ${parsed.reason}`); return 0; }
    const subs = this.subscribers(rec.uid);
    if (!subs.size) return 0;
    // ★ 零拷贝：v1 帧直接把**同一个 Buffer** 发出去；裸帧才补头。
    const out = relayFrame(parsed, rec.uid);
    let n = 0;
    for (const ws of subs) {
      if (ws.readyState !== 1) continue;
      try { ws.send(out, { binary: true }); n += 1; } catch { /* 忽略单连接 */ }
    }
    this.stats.frames += n;
    return n;
  }

  // ── 离线广播 ────────────────────────────────────────────────────────
  broadcastOffline(uid, reason) {
    const subs = this.subscribers(uid);
    for (const ws of subs) snd(ws, 'device-offline', { uid, reason, at: Date.now() });
    this.subscriptions.delete(uid);
    // 给所有管理端推一份新设备表（在线态变了）
    for (const { ws, ident } of this.registry.listAdmins()) {
      // 设备表查询在 server 层做（避免 router 直接依赖 Fastify）；这里只发通知让它重拉
      snd(ws, 'devices-changed', { uid, online: false });
    }
    return subs.size;
  }

  statsSnapshot() { return { ...this.stats, pending: this.pending.size }; }
}
