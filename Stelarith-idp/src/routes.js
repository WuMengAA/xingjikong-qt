// REST 路由：/oauth/*（oauth 域名）、/api/auth/*（login 域名）、/health、/.well-known/*
// 服务内不做 Host 硬分流（CF 可把两域名回源同一实例），靠路径区分。
import { CONFIG } from './config.js';
import { getClient } from './clients.js';
import { redirectTarget, PRIMARY_ORIGIN } from './redirects.js';
import { sign, verify } from './tokens.js';
import {
  checkAuthorize, userIdFromSession, buildAuthorizeRedirect, exchangeCode, userinfo,
} from './oauth.js';

/** 从请求里取客户端凭据：form-urlencoded / JSON body / HTTP Basic 三种（对齐站点 token 端点）。 */
function clientSecretOf(req, body) {
  const auth = req.headers?.authorization || '';
  if (auth.toLowerCase().startsWith('basic ')) {
    try {
      const raw = Buffer.from(auth.slice(6), 'base64').toString('utf8');
      return raw.includes(':') ? raw.slice(raw.indexOf(':') + 1) : '';
    } catch { return ''; }
  }
  return String(body?.client_secret ?? '').trim();
}

function bearerOf(req) {
  const auth = req.headers?.authorization || '';
  if (auth.toLowerCase().startsWith('bearer ')) return auth.slice(7).trim();
  return '';
}

export function registerRoutes(app, ctx) {
  const { accounts, codes, secret } = ctx;

  // ── 统一入口跳转（用户裁决「选项 2」，见 redirects.js 头注释） ────────────
  // 必须在所有路由之前注册：浏览器打到 oauth./login. 的导航请求先被这里接走，
  // 免得落到「骨架无页面 → 401 JSON」或 404。API/探活请求不受影响。
  app.addHook('onRequest', async (req, reply) => {
    const raw = String(req.raw?.url || req.url || '/');
    const qi = raw.indexOf('?');
    const target = redirectTarget({
      host: req.headers?.host,
      method: req.method,
      path: qi >= 0 ? raw.slice(0, qi) : raw,
      search: qi >= 0 ? raw.slice(qi) : '',
      accept: req.headers?.accept,
    });
    if (!target) return;
    // 302 而非 301：入口域名日后可能改回真反代，301 会被浏览器长期缓存
    return reply.code(302).header('location', target).header('cache-control', 'no-store').send();
  });

  // ── 健康检查（隔离验收探活用；站点旧云端无 /health，别拿它探活） ──────────
  app.get('/health', async () => ({
    ok: true, service: 'stelarith-idp', issuer: CONFIG.OAUTH_ISSUER,
    loginBase: CONFIG.LOGIN_BASE, accounts: accounts.dbPath ? 'connected' : 'unset',
    codes: codes.size,
  }));

  // ── login 域名：账号登录 / 注册 API（无 UI，登录页等点单） ────────────────
  // 登录 = scrypt 验密（对齐站点 auth.ts:226）→ 签自包含会话令牌。
  // 会话令牌是 authorize 的「用户已在场」替代凭据（见 oauth.js 头注释）。
  app.post('/api/auth/login', async (req, reply) => {
    const b = req.body || {};
    const identifier = String(b.identifier ?? b.username ?? '').trim();
    const password = String(b.password ?? '');
    if (!identifier || !password) {
      return reply.code(400).send({ ok: false, error: '缺少账号或密码' });
    }
    const user = accounts.verifyLogin(identifier, password);
    if (!user) return reply.code(401).send({ ok: false, error: '账号或密码不正确' });
    const token = sign(
      { kind: 'session', sub: user.id, iss: CONFIG.LOGIN_BASE },
      secret,
      CONFIG.SESSION_TTL_MS
    );
    return reply.send({
      ok: true,
      token,
      user: { id: user.id, username: user.username, displayName: user.displayName, role: user.role },
    });
  });

  // 注册：迁移期账号库只读，**不开放注册写库**（用户裁决「迁移 website 站点」，
  // 注册入口归 website；本服务只提供代理探测，明确 501 而不是假装成功）。
  app.post('/api/auth/register', async (_req, reply) => reply.code(501).send({
    ok: false, error: 'NOT_IMPLEMENTED',
    hint: '迁移期账号真源在 website，注册请走 login.245959623.xyz 的 website 注册入口；本服务骨架不写账号库（ACCOUNT_DB_READONLY）。',
  }));

  // 会话校验（供 login 域名前端/OAuth 同意页将来使用）
  app.get('/api/auth/session', async (req) => {
    const body = verify(bearerOf(req), secret);
    if (!body || body.kind !== 'session') return { ok: false, authenticated: false };
    return { ok: true, authenticated: true, sub: body.sub, iss: body.iss };
  });

  // ── oauth 域名：authorize / token / userinfo ────────────────────────────
  // authorize：骨架无同意页（等点单），用会话令牌证明「用户已在场且已授权」。
  // state 原样回带；code 绑定 client_id + redirect_uri。
  app.get('/oauth/authorize', async (req, reply) => {
    const q = req.query || {};
    const chk = checkAuthorize(accounts.db, q);
    if (!chk.ok) return reply.code(400).send({ ok: false, error: chk.code, error_description: chk.error });
    const sessionToken = String(q.session_token || '').trim() || bearerOf(req);
    const uid = userIdFromSession(sessionToken, secret);
    if (!uid) {
      return reply.code(401).send({
        ok: false, error: 'login_required',
        hint: '骨架阶段无同意页：请先 POST /api/auth/login 拿 token，以 session_token 传入（或 Bearer）。同意页 UI 等点单。',
      });
    }
    const user = accounts.getUserById(uid);
    if (!user) return reply.code(401).send({ ok: false, error: 'login_required' });
    const code = codes.issue({
      userId: user.id, clientId: chk.client.id, redirectUri: chk.redirectUri,
      state: chk.state, scope: chk.scope,
    });
    return reply.redirect(buildAuthorizeRedirect(chk.redirectUri, code, chk.state));
  });

  app.post('/oauth/token', async (req, reply) => {
    const b = req.body || {};
    const r = exchangeCode({
      db: accounts.db, codes, params: b,
      clientSecret: clientSecretOf(req, b), secret,
    });
    return reply.code(r.status).send(r.body);
  });

  app.get('/oauth/userinfo', async (req, reply) => {
    const token = bearerOf(req) || String(req.query?.access_token || '').trim();
    const r = userinfo({ db: accounts.db, accounts, token, secret });
    return reply.code(r.status).send(r.body);
  });

  // 发现文档（OAuth 客户端可选读；不暴露密钥）
  //
  // ⚠️ 这里的端点分布在两个域，是「选项 2」的直接后果，不是笔误：
  //   浏览器授权页与同意页由站点 www 提供（oauth.* 只做 302 门牌，见 redirects.js），
  //   而授权码由**站点**的 oauth.ts 签发并存在站点的进程内 CodeStore 里，
  //   本站的 CodeStore 看不到它 —— 所以 token/userinfo 必须指向能真正兑换的 www。
  //   如果指向本站，客户端会拿到 invalid_grant（本站没有这个 code）。
  //   authorization_endpoint 仍写 oauth.*：那是给人（浏览器）的入口，302 之后落到 www 页面。
  app.get('/.well-known/oauth-authorization-server', async () => ({
    issuer: CONFIG.OAUTH_ISSUER,
    authorization_endpoint: `${CONFIG.OAUTH_ISSUER}/oauth/authorize`,
    token_endpoint: `${PRIMARY_ORIGIN}/oauth/token`,
    userinfo_endpoint: `${PRIMARY_ORIGIN}/oauth/userinfo`,
    grant_types_supported: ['authorization_code'],
    response_types_supported: ['code'],
    token_endpoint_auth_methods_supported: ['client_secret_post', 'client_secret_basic', 'none'],
  }));

  // 客户端只读摘要（脱敏，不回 secret）
  app.get('/oauth/clients', async () => {
    const rows = accounts.db.prepare('SELECT id,name,description,loopback,scopes,default_scope,enabled FROM oauth_clients').all();
    return { ok: true, clients: rows.map((r) => ({ ...r, secret: undefined })) };
  });
}
