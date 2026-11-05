// 握手与鉴权（用户方案模块①）
//   · 被控端：连上后 HANDSHAKE_TIMEOUT_MS 内必须发 register，否则 4002 踢掉。
//   · 管理端：连上后必须发 auth（带 token / ticket），否则不发任何数据、超时踢掉。
//   · 未注册期按源 IP 限流（防握手风暴），复用现役 hitRate 口径。
//
// ⚠️ 兼容性红线：被控端 register 的 payload 形状与回执**逐字照抄现役**
//    index.js:3082-3225：v1 回 `registered`（带 heartbeatMs / timeoutMs /
//    classCode / className / latest 等），旧扁平回 `registration-ok`。
//    少一个字段就可能让现役被控端心跳/OTA 行为漂移。

import { CONFIG } from '../config.js';
import { parseIncoming, wrapOutgoing, errorFrame, ERR } from '../protocol/codec.js';
import { authenticateAgent, authenticateAdmin } from '../rbac/middleware.js';
import { identityFromAuth } from '../rbac/identity.js';

/** 简易滑动窗口限流（键 -> {count, resetAt}）。 */
export class RateLimiter {
  constructor() { this.m = new Map(); }
  hit(key, max, windowMs) {
    const now = Date.now();
    let e = this.m.get(key);
    if (!e || e.resetAt <= now) { e = { count: 0, resetAt: now + windowMs }; this.m.set(key, e); }
    e.count += 1;
    if (e.count > max) return false;
    if (this.m.size > 10000) for (const [k, v] of this.m) if (v.resetAt <= now) this.m.delete(k);
    return true;
  }
}

/** 给 ws 发一条规范化消息（自动按对端 v1/legacy 选择形状）。 */
export function snd(ws, type, payload = {}, id = '') {
  if (ws.readyState !== 1) return false;
  try { ws.send(wrapOutgoing(!!ws.__v1, type, payload, id)); return true; }
  catch { return false; }
}
export function sndErr(ws, code, detail, extra = {}) {
  if (ws.readyState !== 1) return;
  try { ws.send(errorFrame(!!ws.__v1, code, detail, extra)); } catch { /* 已断 */ }
}

/** 注册回执：把现役被控端依赖的字段一次给全。 */
export function registerAck(ws, rec, { store } = {}) {
  const payload = {
    heartbeatMs: CONFIG.HEARTBEAT_MS,
    timeoutMs: CONFIG.HEARTBEAT_TIMEOUT_MS,
    uid: rec.uid,
    classCode: rec.classId || '',
    className: '',
    // OTA：新后端并存期不下发升级（现役 8788 负责），latest:null = 「未知」而不是「已是最新」
    latest: null, updateMandatory: false,
  };
  snd(ws, ws.__v1 ? 'registered' : 'registration-ok', payload);
}

/** 被控端握手：返回 rec 或 null（已回错误帧/已关连接）。 */
export async function handleAgentHandshake(ws, data, ctx) {
  const { registry, limiter, rip, log, store } = ctx;
  if (!limiter.hit(`wshs:${rip}`, CONFIG.HANDSHAKE_RATE_MAX, CONFIG.HANDSHAKE_RATE_WINDOW_MS)) {
    log(`[gateway] 握手风暴限流 ip=${rip}`);
    try { ws.terminate(); } catch { /* 已断 */ }
    return null;
  }
  const p = parseIncoming(data.toString('utf8'));
  if (!p.ok) { sndErr(ws, p.code, p.detail, { ip: rip }); return null; }
  if (!p.legacy) ws.__v1 = true;
  if (p.type !== 'register') {
    sndErr(ws, 'AUTH_REQUIRED', `握手期只认 register，收到的是 ${p.type}`, { ip: rip });
    return null;
  }
  const pay = p.payload || {};
  const r = await authenticateAgent({
    uid: pay.uid, token: pay.token, fingerprint: pay.fp,
  });
  if (!r.ok) { sndErr(ws, r.code || 'BAD_TOKEN', r.reason, { ip: rip }); return null; }
  if (!r.uid) { sndErr(ws, 'BAD_PAYLOAD', 'register 缺 uid'); return null; }

  // 租户/班级：票签的优先，其次 register 自报（现役被控端报 classCode/className）。
  const schoolId = r.tenantId || String(pay.schoolId || pay.tenantId || '').trim() || 'tn_default';
  const classId = r.classId || String(pay.classCode || '').trim();
  const rec = registry.addAgent(r.uid, ws, {
    schoolId, classId, mode: r.mode, version: pay.version || '', caps: pay.caps || null,
  });
  // 现役被控端 register 是「设备发现」的唯一入口：必须同步落 store 设备表，
  // 否则管理端 auth 后的 `devices` / REST /api/devices 恒空（核心页设备清单空白）。
  // register 的 name 与现役 index.js:3198-3209 regMeta 同口径；school 必须存在
  // 才 upsert（FK），缺则先补一条最小租户记录，不让首台设备因外键丢登记。
  if (store) {
    try {
      if (!(await store.getSchool(schoolId))) await store.upsertSchool({ id: schoolId, name: schoolId });
      await store.upsertDevice(schoolId, classId, {
        id: r.uid,
        name: String(pay.name || pay.uid || '').trim() || r.uid,
        mac: '', status: 'online', version: String(pay.version || ''),
        role: 'classroom', capabilities: pay.caps || {},
      });
    } catch (e) {
      log(`[gateway] 设备 ${r.uid} 落库失败：${e.message}`);
    }
  }
  registerAck(ws, rec);
  log(`[gateway] 被控端已注册 uid=${rec.uid} school=${schoolId} class=${classId || '(未分班)'} v1=${!!ws.__v1}`);
  return rec;
}

/** 管理端握手：auth 通过后登记、推初始设备表（按 scopes 过滤）。 */
export async function handleAdminHandshake(ws, data, ctx) {
  const { registry, store, log } = ctx;
  const p = parseIncoming(data.toString('utf8'));
  if (!p.ok) { sndErr(ws, p.code, p.detail); return null; }
  if (!p.legacy) ws.__v1 = true;
  if (p.type !== 'auth') {
    sndErr(ws, 'AUTH_REQUIRED', `管理端握手期只认 auth，收到的是 ${p.type}`);
    return null;
  }
  const pay = p.payload || {};
  const r = await authenticateAdmin({ token: pay.token, ticket: pay.ticket });
  if (!r.ok) { sndErr(ws, 'AUTH_FAILED', r.reason); return null; }
  const ident = identityFromAuth(r);
  registry.addAdmin(ident, ws);
  ws.__ident = ident;
  snd(ws, 'admin-ready', { viewers: registry.adminCount() });
  // 初始设备表：按身份过滤 + 脱敏（跨租户设备绝不出现在这条连接上）。
  // 系统身份（静态令牌）tenantId 为 null ⇒ 必须遍历所有学校，否则只查 tn_default
  // 会漏掉全部真实租户的设备（冒烟测到的真 bug：admin-ready 后设备表恒空）。
  const { filterDevices: fd, maskDevice } = await import('../rbac/identity.js');
  let all;
  if (ident.tenantBypass) {
    all = [];
    for (const s of await store.listSchools())
      all.push(...(await store.listDevices(s.id, null)));
  } else {
    all = await store.listDevices(ident.tenantId || 'tn_default', null);
  }
  const visible = fd(ident, all).map((d) => maskDevice(ident, d));
  snd(ws, 'devices', { devices: visible, at: new Date().toISOString() });
  log(`[gateway] 管理端已鉴权 mode=${r.mode} uid=${ident.uid || '(系统)'} tenant=${ident.tenantId || '*'}`);
  return ident;
}
