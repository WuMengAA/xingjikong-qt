// OAuth 客户端校验：只读 website DB 的 oauth_clients 表，与站点 oauth-clients.ts 同口径。
//   - src/lib/server/oauth-clients.ts:72   PUBLIC_CLIENT_SECRET = "PUBLIC"（公开客户端哨兵）
//   - :290  validateClient：公开客户端必须「明确不带」secret；其余 timingSafeEqual
//   - :314  validateRedirectUri：登记地址精确匹配（忽略结尾斜杠）或 loopback
//           http://127.0.0.1:<任意端口>/oauth-callback；不匹配硬失败，绝不回退默认地址
//   - :334  resolveScope：把请求 scope 收敛到登记范围，空则回落 defaultScope
//
// 迁移期只读：不实现动态注册 registerDeviceClient（要写库），骨架阶段拒绝未知客户端。
import crypto from 'node:crypto';

const PUBLIC_CLIENT_SECRET = 'PUBLIC';

export function listClients(db) {
  const rows = db.prepare(`SELECT id, name, description, secret, redirect_uris, loopback,
    scopes, default_scope, enabled FROM oauth_clients`).all();
  return rows.map((r) => ({
    id: r.id,
    name: r.name || r.id,
    description: r.description || '',
    secret: r.secret || '',
    redirectUris: parseList(r.redirect_uris),
    loopback: r.loopback === 1 || r.loopback === true,
    scopes: parseList(r.scopes),
    defaultScope: r.default_scope || 'profile',
    enabled: r.enabled !== 0 && r.enabled !== false,
  }));
}

function parseList(s) {
  try {
    const v = JSON.parse(s || '[]');
    return Array.isArray(v) ? v.filter((x) => typeof x === 'string').map((x) => x.trim()).filter(Boolean) : [];
  } catch { return []; }
}

export function getClient(db, clientId) {
  const id = String(clientId || '').trim();
  return listClients(db).find((c) => c.id === id && c.enabled) || null;
}

/** 常量时间比较；长度不同直接 false（不按长度提前返回泄露信息）。 */
function safeEqual(a, b) {
  const ab = Buffer.from(a, 'utf8');
  const bb = Buffer.from(b, 'utf8');
  if (ab.length !== bb.length) return false;
  return crypto.timingSafeEqual(ab, bb);
}

/**
 * 公开客户端（secret==='PUBLIC'）不是「跳过校验」：信任从「客户端持密钥」
 * 换成「用户已授权 + 回拨地址唯一」。要求对方**明确不带** secret，
 * 避免把「带错 secret」与「公开客户端」混为一谈。
 */
export function validateClient(rec, secret) {
  if (!rec || !rec.enabled) return false;
  if (rec.secret === PUBLIC_CLIENT_SECRET) return String(secret ?? '').trim() === '';
  if (!rec.secret) return false;               // 密钥没配 = 不发放令牌
  return safeEqual(rec.secret, String(secret ?? ''));
}

/** 忽略结尾斜杠的归一化（站点 :308 注释语义；原正则 /\/+$/ 去尾部 /）。 */
export function normalizeUri(s) {
  return String(s || '').trim().replace(/\/+$/, '');
}

export function validateRedirectUri(rec, uri) {
  const raw = String(uri || '').trim();
  if (!raw || !rec) return false;
  const allowlist = (rec.redirectUris || []).map(normalizeUri).filter(Boolean);
  if (allowlist.includes(normalizeUri(raw))) return true;
  if (rec.loopback) {
    try {
      const u = new URL(raw);
      return u.protocol === 'http:' && u.hostname === '127.0.0.1' && u.pathname.endsWith('/oauth-callback');
    } catch { return false; }
  }
  // 不匹配必须硬失败：回拨地址是授权码唯一的投递出口，放行 = 把 code 送给别人的域名。
  return false;
}

export function resolveScope(rec, requested) {
  const allowed = rec?.scopes || [];
  const asked = String(requested ?? '').split(/[\s,]+/).map((s) => s.trim()).filter(Boolean);
  const granted = allowed.length ? asked.filter((s) => allowed.includes(s)) : asked;
  if (granted.length) return granted.join(' ');
  return rec?.defaultScope || allowed[0] || 'profile';
}
