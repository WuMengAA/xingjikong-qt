// AuthMiddleware + TenantMiddleware（用户方案 m07138 模块③）
//
// 两个中间件分别管「你是谁」与「你能碰哪个租户/班」。
// ⚠️ 铁律：REST 每个路由都必须先过这两层；任何 handler 里出现不带 school_id 的
//    SQL/查询都视为违规（test-rbac-gate.mjs 静态断言会守）。
//
// 与现役 Stelarith-cloud 权限链的区别（如实记录）：现役的静态 VIEWER_TOKEN 是
// tenantBypass=true，所有回归测试靠它恒真；新后端把「系统身份」显式建模成
// identityFromAuth().tenantBypass，REST 与 WS 统一走 canAccess()，不再有两套判据。

import { safeEqual } from '../protocol/codec.js';
import { identityFromAuth, canAccess } from './identity.js';
import { CONFIG } from '../config.js';

/** HS256 JWT 校验（零依赖，node:crypto）。用户方案「校验 JWT Token（管理端）」。 */
export async function verifyJwt(token) {
  const { createHmac, timingSafeEqual } = await import('node:crypto');
  if (!CONFIG.JWT_SECRET) return { ok: false, reason: '服务端未配 JWT_SECRET' };
  const parts = String(token || '').split('.');
  if (parts.length !== 3) return { ok: false, reason: 'JWT 不是三段' };
  const [h, p, s] = parts;
  const expect = createHmac('sha256', CONFIG.JWT_SECRET).update(`${h}.${p}`).digest('base64url');
  const a = Buffer.from(expect), b = Buffer.from(s);
  if (a.length !== b.length || !timingSafeEqual(a, b)) return { ok: false, reason: 'JWT 签名不对' };
  let claims;
  try { claims = JSON.parse(Buffer.from(p, 'base64url').toString('utf8')); }
  catch { return { ok: false, reason: 'JWT 载荷坏' }; }
  if (claims.exp && Number(claims.exp) * 1000 < Date.now()) return { ok: false, reason: 'JWT 已过期' };
  if (!claims.tenantId) return { ok: false, reason: 'JWT 缺 tenantId' };
  return {
    ok: true, mode: 'jwt', uid: claims.sub || null,
    tenantId: String(claims.tenantId), scopes: claims.scopes || null,
  };
}

/** 管理端鉴权：JWT 优先，静态令牌兜底（与现役「票优先、静态兜底」同构）。 */
export async function authenticateAdmin({ token, ticket }) {
  if (token && !safeEqual(token, CONFIG.ADMIN_TOKEN)) {
    const jwt = await verifyJwt(token);
    if (jwt.ok) return jwt;
    return { ok: false, reason: jwt.reason === '服务端未配 JWT_SECRET' ? '管理端令牌不对' : jwt.reason };
  }
  if (token && safeEqual(token, CONFIG.ADMIN_TOKEN)) return { ok: true, mode: 'static', uid: null };
  if (ticket) {
    // 站点短票据：与设备票同一个可注入 verifier（见 config.setTicketVerifier）
    const { verifyAgentTicket } = await import('../config.js');
    const r = verifyAgentTicket(ticket, '');
    if (r.ok) return { ok: true, mode: 'ticket', uid: r.uid || null, tenantId: r.tenantId, scopes: r.scopes };
    return { ok: false, reason: r.reason || '票据校验失败' };
  }
  return { ok: false, reason: 'auth 消息里既没有 token 也没有 ticket' };
}

/** 被控端鉴权：静态令牌 或 设备票（票验通则 uid 必须等于票里签的 uid）。 */
export async function authenticateAgent({ uid, token, fingerprint }) {
  const { verifyAgentTicket } = await import('../config.js');
  if (token) {
    const t = verifyAgentTicket(String(token), String(fingerprint || ''));
    if (t.ok) {
      const claimed = String(uid || '').trim();
      if (!t.uid) return { ok: false, reason: '票里没有 uid', code: 'BAD_TOKEN' };
      if (claimed && claimed !== t.uid)
        return { ok: false, reason: 'register 的 uid 与设备票不一致', code: 'BAD_PAYLOAD' };
      return {
        ok: true, mode: 'agent-ticket', uid: t.uid,
        tenantId: t.tenantId || '', classId: t.classCode || '', owner: t.owner || '',
      };
    }
  }
  if (!safeEqual(token, CONFIG.AGENT_TOKEN))
    return { ok: false, reason: token ? '票据与静态令牌均校验失败' : '未提供令牌或设备票', code: 'BAD_TOKEN' };
  return { ok: true, mode: 'static', uid: String(uid || '').trim(), tenantId: '', classId: '' };
}

/**
 * Fastify onRequest 钩子：AuthMiddleware + TenantMiddleware 一次装好。
 * 把身份挂到 req.identity，后续 handler 只准用 req.identity + 显式 schoolId/classId。
 */
export function installMiddlewares(app, { state }) {
  app.addHook('onRequest', async (req) => {
    // 公开路径（健康检查 / OTA 等）不鉴权，但也不给任何身份
    if (req.url.startsWith('/health') || req.url.startsWith('/api/public/')) {
      req.identity = { uid: null, tenantId: null, scopes: null, tenantBypass: false, mode: 'none' };
      return;
    }
    const hdr = req.headers.authorization || '';
    const token = hdr.startsWith('Bearer ') ? hdr.slice(7).trim() : '';
    const auth = await authenticateAdmin({ token });
    if (!auth.ok) {
      const e = new Error(auth.reason); e.statusCode = 401; throw e;
    }
    req.identity = identityFromAuth(auth);

    // TenantMiddleware：URL / body 里带 schoolId 时必须与身份一致（系统身份放行）。
    const claimed = req.query?.schoolId || req.body?.schoolId || null;
    if (claimed && !req.identity.tenantBypass && String(claimed) !== String(req.identity.tenantId)) {
      const e = new Error('跨租户访问被拒绝'); e.statusCode = 403; throw e;
    }
    // 黑名单（JWT 登出）
    if (token && await state.isTokenBlacklisted(token)) {
      const e = new Error('令牌已失效，请重新登录'); e.statusCode = 401; throw e;
    }
  });
  app.setErrorHandler((err, req, reply) => {
    reply.code(err.statusCode || 500).send({ ok: false, code: err.statusCode === 403 ? 'FORBIDDEN' : 'AUTH_FAILED', message: err.message });
  });
}

/** 路由内二次校验：目标班的 tenantId + scope（供指令下发等敏感操作）。 */
export function requireClassAccess(ident, schoolId, classId, scope = 'device:command') {
  return canAccess(ident, classId, { tenantId: schoolId, scope });
}
