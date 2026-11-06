// OAuth2 协议编排（纯函数层，可独立单测）。对齐站点三端点契约：
//   - /oauth/authorize → /oauth/token → /oauth/userinfo
//   - token 返回体同时给 access_token 与 token（同一值）：站点 token/+server.ts 明载
//     「桌面端读 token 且已装在用户机器上，改字段名＝逼重装」
//   - userinfo 字段集对齐站点 userinfo/+server.ts（sub/id/username/.../issuer）
//
// 【骨架接缝，必须如实标注】真实 authorize 要「已登录用户 + 同意页」。
// 本骨架无 UI（裁决：登录页/同意页等点单），用 login API 签发的会话令牌作为
// 「用户已在场且已授权」的替代凭据：authorize 校验 session 令牌 → 签发 code。
// 将来同意页落地时，只把 `sessionToken` 换成 cookie/会话查找，下游 token/userinfo 零改动。
import { CONFIG } from './config.js';
import { getClient, validateClient, validateRedirectUri, resolveScope } from './clients.js';
import { sign, verify } from './tokens.js';

/** authorize 参数校验 → {ok, client, scope} 或 {ok:false, code, error}。 */
export function checkAuthorize(db, q) {
  const clientId = String(q.client_id || '').trim();
  const redirectUri = String(q.redirect_uri || '').trim();
  const state = String(q.state || '').trim();
  if (!clientId) return { ok: false, code: 'invalid_request', error: '缺少 client_id' };
  const client = getClient(db, clientId);
  if (!client) return { ok: false, code: 'invalid_client', error: '未登记的客户端' };
  if (!validateRedirectUri(client, redirectUri)) {
    return { ok: false, code: 'invalid_request', error: '回拨地址不在客户端登记范围内' };
  }
  // 公开客户端（无密钥）靠「用户已授权 + 回拨地址唯一」，authorize 不校验 secret。
  const scope = resolveScope(client, q.scope);
  return { ok: true, client, redirectUri, state, scope };
}

/**
 * 从会话令牌解析用户 id。会话令牌由 /api/auth/login 用同一 SESSION_SECRET 签发，
 * 载荷 {sub, kind:'session'}。返回 user id 或 null。
 */
export function userIdFromSession(sessionToken, secret) {
  const body = verify(sessionToken, secret);
  if (!body || body.kind !== 'session' || !body.sub) return null;
  return Number(body.sub) || null;
}

/** 构造 authorize 成功时的重定向 URL（code + state 原样回带）。 */
export function buildAuthorizeRedirect(redirectUri, code, state) {
  const u = new URL(redirectUri);
  u.searchParams.set('code', code);
  if (state) u.searchParams.set('state', state);
  return u.toString();
}

/** token 端点：authorization_code 兑换。返回 {status, body}。 */
export function exchangeCode({ db, codes, params, clientSecret, secret }) {
  const grantType = String(params.grant_type || '').trim();
  if (grantType !== 'authorization_code') {
    return { status: 400, body: { error: 'unsupported_grant_type' } };
  }
  const clientId = String(params.client_id || '').trim();
  const client = getClient(db, clientId);
  if (!client || !validateClient(client, clientSecret)) {
    return { status: 401, body: { error: 'invalid_client' } };
  }
  const code = String(params.code || '').trim();
  const rec = codes.consume(code);
  if (!rec) return { status: 400, body: { error: 'invalid_grant', error_description: '授权码无效或已使用' } };
  // code 绑定 client_id 与 redirect_uri：拿去别处用不了（站点 token/+server.ts 同口径）。
  if (rec.clientId !== clientId || rec.redirectUri !== String(params.redirect_uri || '').trim()) {
    return { status: 400, body: { error: 'invalid_grant', error_description: '授权码与客户端/回拨地址不匹配' } };
  }
  const accessToken = sign(
    { kind: 'access', sub: rec.userId, clientId, scope: rec.scope, iss: CONFIG.OAUTH_ISSUER },
    secret,
    CONFIG.SESSION_TTL_MS
  );
  // 同时给 access_token 与 token（同一值）：桌面端读 token，改字段名＝逼重装。
  return {
    status: 200,
    body: {
      access_token: accessToken,
      token: accessToken,
      token_type: 'Bearer',
      expires_in: Math.floor(CONFIG.SESSION_TTL_MS / 1000),
      scope: rec.scope,
    },
  };
}

/** userinfo：Bearer（或 ?access_token=）→ 字段集 + entitlements。返回 {status, body}。 */
export function userinfo({ db, accounts, token, secret }) {
  const body = verify(token, secret);
  if (!body || body.kind !== 'access') {
    return { status: 401, body: { error: 'invalid_token' } };
  }
  const user = accounts.getUserById(Number(body.sub));
  if (!user) return { status: 401, body: { error: 'invalid_token', error_description: '用户不存在' } };
  const entitlements = accounts.entitlementsOf(user.id);
  return {
    status: 200,
    body: {
      sub: String(user.id),
      id: user.id,
      username: user.username,
      preferred_username: user.username,
      name: user.displayName,
      display_name: user.displayName,
      nickname: user.displayName,
      email: user.email,
      avatar: sanitizeAvatar(user.avatar),
      picture: sanitizeAvatar(user.avatar),
      role: user.role,
      verified: user.verified,
      email_verified: user.verified,
      issuer: CONFIG.OAUTH_ISSUER,
      // 迁移期只读透出「星集控使用权及相关权利」；权利清单/写入接口等点单。
      entitlements,
      scope: body.scope || '',
    },
  };
}

/** 头像脏值归空串（站点 userinfo 同口径：脏值只给空串，不编造默认地址）。 */
function sanitizeAvatar(a) {
  if (typeof a !== 'string') return '';
  const s = a.trim();
  if (!s || /[\u0000-\u001f]/.test(s)) return '';
  return s;
}
