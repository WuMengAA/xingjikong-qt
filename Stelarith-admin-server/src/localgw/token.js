// 本地 API 网关短效令牌（用户方案模块⑤）
//
// 场景：被控端在局域网开了 127.0.0.1:8080，云端生成一个**短效、仅限当前设备**
// 的 Local Token 下发给手机 / ClassIsland 插件，手机连教室局域网即可直控，
// 不消耗云端流量。
//
// 令牌形状（HMAC-SHA256 签名，零依赖）：
//   base64url(payload).base64url(sig)
//   payload = {v:1, uid, tenantId, classId, perms:[], iat, exp, nonce}
// ⚠️ 权限钉死到单台设备：payload 带 uid，校验时传入的 uid 必须相等；
//    perm 白名单只给本地控制必需项，绝不含"跨班/跨租户"能力。

import { createHmac, randomBytes, timingSafeEqual } from 'node:crypto';
import { CONFIG } from '../config.js';

const LOCAL_PERMS = Object.freeze([
  'device:view', 'device:command', 'island:notify', 'media:play',
]);

function b64url(buf) { return Buffer.from(buf).toString('base64url'); }
function sign(payloadStr) {
  return b64url(createHmac('sha256', CONFIG.LOCAL_TOKEN_SECRET).update(payloadStr).digest());
}

/**
 * 签发一枚短效本地令牌。
 * @param {{uid:string, tenantId?:string, classId?:string, perms?:string[], ttlMs?:number, state?:object}} o
 */
export async function mintLocalToken({ uid, tenantId = '', classId = '', perms = [], ttlMs, state } = {}) {
  if (!uid) throw new Error('mintLocalToken 缺 uid');
  const now = Date.now();
  const ttl = Number(ttlMs) > 0 ? Number(ttlMs) : CONFIG.LOCAL_TOKEN_TTL_MS;
  const allowed = perms.filter((p) => LOCAL_PERMS.includes(p));
  const payload = {
    v: 1, uid: String(uid), tenantId: String(tenantId), classId: String(classId),
    perms: allowed.length ? allowed : ['device:view'],
    iat: now, exp: now + ttl, nonce: randomBytes(8).toString('hex'),
  };
  const body = b64url(JSON.stringify(payload));
  const token = `${body}.${sign(body)}`;
  if (state) await state.appendEvent({ kind: 'local-token', uid, tenantId, classId, exp: payload.exp });
  return { token, payload };
}

/**
 * 校验本地令牌。
 * @returns {{ok:boolean, reason?:string, payload?:object}}
 */
export function verifyLocalToken(token, { uid, perm } = {}) {
  const parts = String(token || '').split('.');
  if (parts.length !== 2) return { ok: false, reason: '本地令牌不是两段' };
  const [body, sig] = parts;
  const expect = sign(body);
  const a = Buffer.from(expect), b = Buffer.from(sig);
  if (a.length !== b.length || !timingSafeEqual(a, b)) return { ok: false, reason: '本地令牌签名不对' };
  let p;
  try { p = JSON.parse(Buffer.from(body, 'base64url').toString('utf8')); }
  catch { return { ok: false, reason: '本地令牌载荷坏' }; }
  if (p.v !== 1) return { ok: false, reason: '本地令牌版本不支持' };
  if (!p.exp || p.exp < Date.now()) return { ok: false, reason: '本地令牌已过期' };
  if (uid && p.uid !== String(uid)) return { ok: false, reason: '本地令牌不是签给这台设备的' };
  if (perm && !(p.perms || []).includes(perm)) return { ok: false, reason: `本地令牌缺 ${perm} 权限` };
  return { ok: true, payload: p };
}

export { LOCAL_PERMS };
