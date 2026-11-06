// 令牌与授权码：无状态 HMAC 自签，不写 website 的 sessions 表（迁移期只读对接）。
//
// 为什么不用站点的 makeToken()：它 INSERT INTO sessions（auth.ts:572），而本服务对
// 账号库是只读连接；且站点 verifyToken() 依赖 sessions 表 + UA 家族突变检测。
// 骨架阶段用 HMAC 自包含令牌（payload.iss/iat/exp/sub/scope + sig），可本地验签、
// 无共享存储；未来账号库迁出后要对齐站点会话模型时，只换本模块即可。
//
// 授权码（/oauth/authorize → /oauth/token）沿用「进程内 Map + 单次使用 + 5 分钟过期」
// 与站点 oauth.ts:66/79 同口径；骨架不落库，重启即失效是可接受的（code 本就短命）。
import crypto from 'node:crypto';

const B64 = 'base64url';

export function sign(payload, secret, ttlMs) {
  const now = Date.now();
  const body = { ...payload, iat: now, exp: now + ttlMs };
  const enc = Buffer.from(JSON.stringify(body)).toString(B64);
  const sig = crypto.createHmac('sha256', secret).update(enc).digest(B64);
  return `${enc}.${sig}`;
}

export function verify(token, secret) {
  if (typeof token !== 'string' || !token.includes('.')) return null;
  const [enc, sig] = token.split('.');
  const want = crypto.createHmac('sha256', secret).update(enc).digest();
  let got;
  try { got = Buffer.from(sig, B64); } catch { return null; }
  if (want.length !== got.length || !crypto.timingSafeEqual(want, got)) return null;
  let body;
  try { body = JSON.parse(Buffer.from(enc, B64).toString('utf8')); } catch { return null; }
  if (!body || typeof body.exp !== 'number' || body.exp < Date.now()) return null;
  return body;
}

/** 进程内授权码仓：单次使用 + 过期清理。 */
export class CodeStore {
  constructor(ttlMs) {
    this.ttlMs = ttlMs;
    this.map = new Map();
  }
  issue(rec) {
    const code = crypto.randomBytes(24).toString(B64);
    this.map.set(code, { ...rec, exp: Date.now() + this.ttlMs });
    return code;
  }
  consume(code) {
    const rec = this.map.get(code);
    if (!rec) return null;
    this.map.delete(code);           // 单次使用：先删再判过期
    if (rec.exp < Date.now()) return null;
    return rec;
  }
  sweep() {
    const now = Date.now();
    for (const [k, v] of this.map) if (v.exp < now) this.map.delete(k);
  }
  get size() { return this.map.size; }
}
