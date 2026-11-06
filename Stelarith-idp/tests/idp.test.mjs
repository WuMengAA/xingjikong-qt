// 独立认证服务测试：L1 纯函数单元 + L2 Fastify inject 端到端（不碰生产账号库/端口）。
// 跑法：node --test tests/idp.test.mjs（或 npm test）
import test from 'node:test';
import assert from 'node:assert/strict';
import { makeFixture } from './fixture.mjs';

// 所有模块用同一份固定密钥，便于端到端验签。
const SECRET = 'idp-test-secret-2026-11-06';

let F;
test.before(() => { F = makeFixture(); });
test.after(() => { F?.cleanup(); });

async function fresh() {
  const { build } = await import('../src/server.js');
  return build({ accountDb: F.dbPath, secret: SECRET });
}

// ───────────────────────── L1 纯函数 ─────────────────────────
test('L1 config: defaultAccountDb 指向仓库根兄弟目录的站点库', async () => {
  const { defaultAccountDb } = await import('../src/config.js');
  const p = defaultAccountDb().replace(/\\/g, '/');
  assert.ok(p.endsWith('/Stelarith-website/stelarith/content/stelarith.db'), p);
  assert.ok(!p.includes('Stelarith-xingjikong-qt/Stelarith-website'), '不能错落到仓库内');
});

test('L1 tokens: sign/verify 往返、篡改/过期/错密钥都拒', async () => {
  const { sign, verify, CodeStore } = await import('../src/tokens.js');
  const t = sign({ kind: 'access', sub: 1 }, SECRET, 60_000);
  assert.equal(verify(t, SECRET).sub, 1);
  assert.equal(verify(t, 'wrong-secret'), null, '错密钥必须拒');
  const [enc, sig] = t.split('.');
  assert.equal(verify(`${enc}.AAAA${sig.slice(4)}`, SECRET), null, '篡改签名必须拒');
  assert.equal(verify('not-a-token', SECRET), null);
  assert.equal(verify(sign({ x: 1 }, SECRET, -1), SECRET), null, '过期必须拒');

  const cs = new CodeStore(50);
  const c = cs.issue({ userId: 1 });
  assert.equal(cs.size, 1);
  assert.ok(cs.consume(c), '首次消费成功');
  assert.equal(cs.consume(c), null, '单次使用：第二次必须拒');
  const c2 = cs.issue({ userId: 2 });
  await new Promise((r) => setTimeout(r, 60));
  assert.equal(cs.consume(c2), null, '过期 code 必须拒');
  cs.issue({ userId: 3 });
  const c4 = cs.issue({ userId: 4 });
  cs.consume(c4);
  cs.sweep();
  assert.ok(cs.size <= 1, 'sweep 清掉过期项');
});

test('L1 clients: 公开客户端哨兵 / 回拨硬失败 / scope 收敛', async () => {
  const { listClients, getClient, validateClient, validateRedirectUri, resolveScope } =
    await import('../src/clients.js');
  const { AccountStore } = await import('../src/account-store.js');
  const a = new AccountStore(F.dbPath).open();
  const db = a.db;
  const clients = listClients(db);
  assert.equal(clients.length, 4, '与生产 oauth_clients 4 条形态对齐（2 公开 + 1 机密 + 1 停用）');
  const pub = getClient(db, 'xingjikong_native');
  assert.equal(pub.secret, 'PUBLIC');
  assert.equal(validateClient(pub, ''), true, '公开客户端明确不带 secret 才过');
  assert.equal(validateClient(pub, 'anything'), false, '带 secret 反而拒');
  const conf = getClient(db, 'voicehub');
  assert.equal(validateClient(conf, 'voicehub-secret-abc'), true);
  assert.equal(validateClient(conf, 'bad'), false);
  assert.equal(validateClient(getClient(db, 'revoked_app'), 'x'), false, '停用客户端拒');
  assert.equal(getClient(db, 'nope'), null);

  // loopback 任意端口放行；非 loopback 且未登记一律硬失败
  assert.equal(validateRedirectUri(pub, 'http://127.0.0.1:51234/oauth-callback'), true);
  assert.equal(validateRedirectUri(pub, 'http://evil.example.com/oauth-callback'), false);
  assert.equal(validateRedirectUri(pub, 'https://127.0.0.1:1/oauth-callback'), false, '必须 http');
  assert.equal(validateRedirectUri(conf, 'https://voicehub.245959623.xyz/api/auth/oauth2/callback/'), true, '结尾斜杠归一');
  assert.equal(validateRedirectUri(conf, 'https://evil.example.com/cb'), false, '绝不回退默认地址');

  // scope 收敛到登记范围
  assert.equal(resolveScope(pub, 'cims profile email'), 'cims profile', 'email 不在 pub 登记范围被剔除');
  assert.equal(resolveScope(pub, null), 'cims', '空回落 defaultScope');
  assert.equal(resolveScope(conf, 'email'), 'email');
  a.close();
});

test('L1 account-store: scrypt 验密 / 歧义 fail-closed / 停用 / 权利', async () => {
  const { AccountStore } = await import('../src/account-store.js');
  const a = new AccountStore(F.dbPath).open();
  assert.ok(a.verifyLogin('WuMengAA', F.testPassword), '精确用户名');
  assert.ok(a.verifyLogin('wumengaa', F.testPassword), '忽略大小写用户名');
  assert.ok(a.verifyLogin('wumeng@example.com', F.testPassword), '邮箱识别');
  assert.equal(a.verifyLogin('WuMengAA', 'wrong'), null, '错密码');
  assert.equal(a.verifyLogin('nobody', F.testPassword), null);
  // DUPcase 既不等于 DupCase 也不等于 dupcase ⇒ 精确查询 miss，
  // lower(username) 命中两条 ⇒ 歧义防线拒绝（站点 auth.ts:212 的真实场景）。
  assert.equal(a.verifyLogin('DUPcase', F.testPassword), null, '大小写变体歧义 fail-closed');
  assert.equal(a.verifyLogin('disabled_user', F.testPassword), null, '停用不可登录');
  assert.ok(a.verifyLogin('pending_user', F.testPassword), 'pending 允许登录');
  const u = a.verifyLogin('WuMengAA', F.testPassword);
  assert.equal(u.passwordHash, undefined, '不把哈希带出去');
  assert.deepEqual(a.entitlementsOf(1), ['xingjikong:use', 'classroom:control']);
  assert.deepEqual(a.entitlementsOf(999), []);
  a.close();
});

test('L1 oauth: checkAuthorize / session / code 兑换 / userinfo', async () => {
  const { AccountStore } = await import('../src/account-store.js');
  const { CodeStore, sign } = await import('../src/tokens.js');
  const { checkAuthorize, userIdFromSession, buildAuthorizeRedirect, exchangeCode, userinfo } =
    await import('../src/oauth.js');
  const a = new AccountStore(F.dbPath).open();
  const db = a.db;
  const codes = new CodeStore(300_000);

  assert.equal(checkAuthorize(db, { client_id: 'nope' }).ok, false);
  assert.equal(checkAuthorize(db, { client_id: 'voicehub', redirect_uri: 'https://evil/cb' }).ok, false);
  const chk = checkAuthorize(db, {
    client_id: 'xingjikong_native', redirect_uri: 'http://127.0.0.1:9000/oauth-callback',
    state: 'S1', scope: 'cims profile email',
  });
  assert.equal(chk.ok, true);
  assert.equal(chk.scope, 'cims profile');

  const sess = sign({ kind: 'session', sub: 1 }, SECRET, 60_000);
  assert.equal(userIdFromSession(sess, SECRET), 1);
  assert.equal(userIdFromSession(sign({ kind: 'access', sub: 1 }, SECRET, 60_000), SECRET), null, 'access 令牌不能当 session');
  assert.equal(userIdFromSession(sess, 'wrong'), null);

  const code = codes.issue({ userId: 1, clientId: 'xingjikong_native',
    redirectUri: 'http://127.0.0.1:9000/oauth-callback', state: 'S1', scope: 'cims profile' });
  const redir = buildAuthorizeRedirect('http://127.0.0.1:9000/oauth-callback', code, 'S1');
  assert.ok(redir.includes('code=') && redir.includes('state=S1'));

  const tokenParams = {
    grant_type: 'authorization_code', client_id: 'xingjikong_native', code,
    redirect_uri: 'http://127.0.0.1:9000/oauth-callback',
  };
  const ex = exchangeCode({ db, codes, params: tokenParams, clientSecret: '', secret: SECRET });
  assert.equal(ex.status, 200);
  assert.equal(ex.body.token, ex.body.access_token, 'token 与 access_token 同值（桌面端兼容）');
  assert.equal(ex.body.token_type, 'Bearer');
  // 重放：必须带齐 client_id（否则会先撞 invalid_client 401，测不到单次使用）
  assert.equal(exchangeCode({ db, codes, params: tokenParams,
    clientSecret: '', secret: SECRET }).status, 400, 'code 单次使用');

  const ui = userinfo({ db, accounts: a, token: ex.body.access_token, secret: SECRET });
  assert.equal(ui.status, 200);
  assert.equal(ui.body.username, 'WuMengAA');
  assert.equal(ui.body.preferred_username, 'WuMengAA');
  assert.deepEqual(ui.body.entitlements, ['xingjikong:use', 'classroom:control']);
  assert.equal(userinfo({ db, accounts: a, token: 'bad', secret: SECRET }).status, 401);
  assert.equal(userinfo({ db, accounts: a, token: sess, secret: SECRET }).status, 401, 'session 令牌不能换 userinfo');
  a.close();
});

// ───────────────────────── L2 Fastify inject 端到端 ─────────────────────────
test('L2 完整链路：login → authorize → token → userinfo（form + JSON + Basic）', async () => {
  const app = await fresh();
  try {
    const health = await app.inject({ method: 'GET', url: '/health' });
    assert.equal(health.statusCode, 200);
    assert.equal(health.json().service, 'stelarith-idp');

    const reg = await app.inject({ method: 'POST', url: '/api/auth/register', payload: {} });
    assert.equal(reg.statusCode, 501, '迁移期不开放注册写库');

    const badLogin = await app.inject({ method: 'POST', url: '/api/auth/login',
      payload: { identifier: 'WuMengAA', password: 'wrong' } });
    assert.equal(badLogin.statusCode, 401);

    const login = await app.inject({ method: 'POST', url: '/api/auth/login',
      payload: { identifier: 'WuMengAA', password: F.testPassword } });
    assert.equal(login.statusCode, 200);
    const session = login.json().token;
    assert.ok(session);

    const sessChk = await app.inject({ method: 'GET', url: '/api/auth/session',
      headers: { authorization: `Bearer ${session}` } });
    assert.equal(sessChk.json().authenticated, true);

    // authorize 无会话 → 401 login_required（骨架无同意页）
    const noSess = await app.inject({ method: 'GET', url: '/oauth/authorize?client_id=xingjikong_native&redirect_uri=http://127.0.0.1:9000/oauth-callback&state=S1' });
    assert.equal(noSess.statusCode, 401);

    // 带会话 → 302 回拨带 code
    const authz = await app.inject({ method: 'GET',
      url: `/oauth/authorize?client_id=xingjikong_native&redirect_uri=${encodeURIComponent('http://127.0.0.1:9000/oauth-callback')}&state=S1&scope=cims%20profile&session_token=${session}` });
    assert.equal(authz.statusCode, 302);
    const loc = new URL(authz.headers.location);
    assert.equal(loc.searchParams.get('state'), 'S1');
    const code = loc.searchParams.get('code');
    assert.ok(code);

    // token 端点：form-urlencoded（公开客户端不带 secret）
    const form = new URLSearchParams({ grant_type: 'authorization_code',
      client_id: 'xingjikong_native', code,
      redirect_uri: 'http://127.0.0.1:9000/oauth-callback' }).toString();
    const tok = await app.inject({ method: 'POST', url: '/oauth/token',
      headers: { 'content-type': 'application/x-www-form-urlencoded' }, payload: form });
    assert.equal(tok.statusCode, 200, tok.body);
    const access = tok.json().access_token;
    assert.equal(tok.json().token, access);

    // userinfo
    const ui = await app.inject({ method: 'GET', url: '/oauth/userinfo',
      headers: { authorization: `Bearer ${access}` } });
    assert.equal(ui.statusCode, 200);
    assert.equal(ui.json().username, 'WuMengAA');
    assert.deepEqual(ui.json().entitlements, ['xingjikong:use', 'classroom:control']);

    // code 重放必须拒
    const replay = await app.inject({ method: 'POST', url: '/oauth/token',
      headers: { 'content-type': 'application/x-www-form-urlencoded' }, payload: form });
    assert.equal(replay.statusCode, 400);

    // 机密客户端：JSON + 正确 secret；错 secret 拒；Basic 也认
    const authz2 = await app.inject({ method: 'GET',
      url: `/oauth/authorize?client_id=voicehub&redirect_uri=${encodeURIComponent('https://voicehub.245959623.xyz/api/auth/oauth2/callback')}&session_token=${session}` });
    const code2 = new URL(authz2.headers.location).searchParams.get('code');
    const cb = 'https://voicehub.245959623.xyz/api/auth/oauth2/callback';
    const badTok = await app.inject({ method: 'POST', url: '/oauth/token', payload: {
      grant_type: 'authorization_code', client_id: 'voicehub', code: code2,
      redirect_uri: cb, client_secret: 'wrong' } });
    assert.equal(badTok.statusCode, 401);
    // 错密钥必须「早退、不烧掉 code」：否则攻击者能用错密钥反复烧毁别人的授权码。
    // 用正确密钥重试同一个 code2 应仍然成功（证明 code 没被消费）。
    const retry = await app.inject({ method: 'POST', url: '/oauth/token', payload: {
      grant_type: 'authorization_code', client_id: 'voicehub', code: code2,
      redirect_uri: cb, client_secret: 'voicehub-secret-abc' } });
    assert.equal(retry.statusCode, 200, retry.body);
    // Basic 凭据传法也认（重新签一个 code）
    const authz3 = await app.inject({ method: 'GET',
      url: `/oauth/authorize?client_id=voicehub&redirect_uri=${encodeURIComponent(cb)}&session_token=${session}` });
    const code3 = new URL(authz3.headers.location).searchParams.get('code');
    const basic = Buffer.from('voicehub:voicehub-secret-abc').toString('base64');
    const okTok = await app.inject({ method: 'POST', url: '/oauth/token',
      headers: { authorization: `Basic ${basic}` }, payload: {
        grant_type: 'authorization_code', client_id: 'voicehub', code: code3,
        redirect_uri: cb } });
    assert.equal(okTok.statusCode, 200, okTok.body);

    // 发现文档 + 客户端摘要脱敏
    const wk = await app.inject({ method: 'GET', url: '/.well-known/oauth-authorization-server' });
    assert.equal(wk.json().issuer, 'https://oauth.245959623.xyz');
    const cl = await app.inject({ method: 'GET', url: '/oauth/clients' });
    const listed = cl.json().clients;
    assert.ok(listed.length >= 1, '客户端摘要非空（防 clients[0] 为空的假绿）');
    for (const c of listed) {
      assert.equal(c.secret, undefined, `客户端 ${c.id} 不得回传密钥`);
      assert.ok(!Object.prototype.hasOwnProperty.call(c, 'secret'), '连键都不该出现');
    }
  } finally {
    await app.closeAll();
    await app.close();
  }
});

// ─────────────── 统一入口跳转（选项 2：oauth./login. 302 到 www） ───────────────
// 裁决来源：用户 m12846 逐字「我选选项2」。
// 设计边界见 src/redirects.js 头注释：只跳浏览器导航，API/探活/发现文档一律不跳。

test('L1 redirects: 根路径按域名落到站点现役页面', async () => {
  const { redirectTarget } = await import('../src/redirects.js');
  assert.equal(
    redirectTarget({ host: 'oauth.245959623.xyz', method: 'GET', path: '/', accept: 'text/html' }),
    'https://www.245959623.xyz/oauth/authorize',
  );
  assert.equal(
    redirectTarget({ host: 'login.245959623.xyz', method: 'GET', path: '/', accept: 'text/html' }),
    'https://www.245959623.xyz/admin/login',
  );
});

test('L1 redirects: 查询串原样保留（state / redirect_uri 不能丢）', async () => {
  const { redirectTarget } = await import('../src/redirects.js');
  const q = '?client_id=xingjikong_native&state=abc&redirect_uri=http%3A%2F%2F127.0.0.1%3A7%2Fcb';
  assert.equal(
    redirectTarget({ host: 'oauth.245959623.xyz', method: 'GET', path: '/', search: q, accept: 'text/html' }),
    `https://www.245959623.xyz/oauth/authorize${q}`,
  );
  // 透传路径也要带查询
  assert.equal(
    redirectTarget({ host: 'oauth.245959623.xyz', method: 'GET', path: '/oauth/authorize', search: q, accept: 'text/html' }),
    `https://www.245959623.xyz/oauth/authorize${q}`,
  );
});

test('L1 redirects: /health 与 /.well-known 永不跳（探活契约 + 发现文档必须由声明 issuer 的这台回答）', async () => {
  const { redirectTarget } = await import('../src/redirects.js');
  for (const p of ['/health', '/.well-known/oauth-authorization-server', '/.well-known/openid-configuration']) {
    assert.equal(
      redirectTarget({ host: 'oauth.245959623.xyz', method: 'GET', path: p, accept: 'text/html' }),
      null, `${p} 不得跳转`,
    );
  }
});

test('L1 redirects: 非浏览器导航一律放行（原生客户端换令牌/探活不能被 302 打断）', async () => {
  const { redirectTarget } = await import('../src/redirects.js');
  const base = { host: 'oauth.245959623.xyz', method: 'GET', path: '/' };
  assert.equal(redirectTarget({ ...base, accept: 'application/json' }), null, 'Accept 无 text/html');
  assert.equal(redirectTarget({ ...base, accept: '' }), null, '无 Accept 头（curl/inject 默认）');
  assert.equal(redirectTarget({ ...base, accept: 'text/html', method: 'POST' }), null, 'POST 不跳');
  assert.equal(redirectTarget({ ...base, accept: 'text/html', method: 'PUT' }), null, 'PUT 不跳');
});

test('L1 redirects: 只认两个入口域名，且不跟随请求 Host 造开放重定向', async () => {
  const { redirectTarget, PRIMARY_ORIGIN } = await import('../src/redirects.js');
  // 非入口域名一律不跳（含直连 127.0.0.1、www 本身、伪造域名）
  for (const host of ['127.0.0.1:8861', 'www.245959623.xyz', 'evil.example.com', '', undefined]) {
    assert.equal(
      redirectTarget({ host, method: 'GET', path: '/', accept: 'text/html' }),
      null, `host=${host} 不得跳`,
    );
  }
  // 目标恒为写死常量，不含请求 Host 的任何片段
  const t = redirectTarget({ host: 'OAUTH.245959623.xyz', method: 'GET', path: '/', accept: 'text/html' });
  assert.ok(t && t.startsWith(PRIMARY_ORIGIN), `大写域名也应识别：${t}`);
  assert.equal(PRIMARY_ORIGIN, 'https://www.245959623.xyz');
});

test('L1 redirects: 带端口的 Host 与未知路径', async () => {
  const { redirectTarget } = await import('../src/redirects.js');
  assert.equal(
    redirectTarget({ host: 'oauth.245959623.xyz:443', method: 'GET', path: '/', accept: 'text/html' }),
    'https://www.245959623.xyz/oauth/authorize', '端口应被剥离',
  );
  // 未知路径不猜，交后续路由 404（不做通配透传，免得把 idp 的 API 路径搬到 www 变 404 页面）
  assert.equal(
    redirectTarget({ host: 'oauth.245959623.xyz', method: 'GET', path: '/api/auth/login', accept: 'text/html' }),
    null,
  );
});

test('L2 端到端: oauth. 根路径 302 到 www，且不带缓存', async () => {
  const app = await fresh();
  try {
    const r = await app.inject({ method: 'GET', url: '/',
      headers: { host: 'oauth.245959623.xyz', accept: 'text/html' } });
    assert.equal(r.statusCode, 302, r.body);
    assert.equal(r.headers.location, 'https://www.245959623.xyz/oauth/authorize');
    assert.equal(r.headers['cache-control'], 'no-store', '302 不能被浏览器长期缓存');
  } finally { await app.closeAll(); await app.close(); }
});

test('L2 端到端: login. 根路径 302 到站点登录页；/health 仍是 200 JSON', async () => {
  const app = await fresh();
  try {
    const r = await app.inject({ method: 'GET', url: '/',
      headers: { host: 'login.245959623.xyz', accept: 'text/html' } });
    assert.equal(r.statusCode, 302);
    assert.equal(r.headers.location, 'https://www.245959623.xyz/admin/login');

    // 同一个 Host 打 /health 必须照常 200（CF/启动器探活靠它）
    const h = await app.inject({ method: 'GET', url: '/health',
      headers: { host: 'login.245959623.xyz', accept: 'text/html' } });
    assert.equal(h.statusCode, 200, h.body);
    assert.equal(h.json().service, 'stelarith-idp');
  } finally { await app.closeAll(); await app.close(); }
});

test('L2 端到端: 发现文档的 token/userinfo 指向 www（本站没有站点的授权码）', async () => {
  const app = await fresh();
  try {
    const wk = await app.inject({ method: 'GET', url: '/.well-known/oauth-authorization-server',
      headers: { host: 'oauth.245959623.xyz' } });
    const b = wk.json();
    assert.equal(b.issuer, 'https://oauth.245959623.xyz', 'issuer 仍是声明的那台');
    assert.equal(b.authorization_endpoint, 'https://oauth.245959623.xyz/oauth/authorize');
    assert.equal(b.token_endpoint, 'https://www.245959623.xyz/oauth/token',
      '授权码由站点签发并存在站点进程内，本站换不了 —— 必须指 www');
    assert.equal(b.userinfo_endpoint, 'https://www.245959623.xyz/oauth/userinfo');
  } finally { await app.closeAll(); await app.close(); }
});

test('L2 端到端: API 调用不被跳转（Accept 非 html 时 authorize 仍走原逻辑）', async () => {
  const app = await fresh();
  try {
    const r = await app.inject({ method: 'GET', url: '/oauth/authorize?client_id=xingjikong_native&redirect_uri=http%3A%2F%2F127.0.0.1%3A7%2Foauth-callback',
      headers: { host: 'oauth.245959623.xyz', accept: 'application/json' } });
    assert.equal(r.statusCode, 401, '无会话应 401 login_required，不是 302');
    assert.equal(r.json().error, 'login_required');
  } finally { await app.closeAll(); await app.close(); }
});
