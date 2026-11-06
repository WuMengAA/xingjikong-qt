// 独立认证服务入口：Fastify + 只读 website 账号库 + 无状态 HMAC 令牌。
// 启动：node src/server.js（或 npm start）。端口默认 8861（IDP_HTTP_PORT 覆盖）。
import Fastify from 'fastify';
import { CONFIG, defaultAccountDb } from './config.js';
import { AccountStore } from './account-store.js';
import { CodeStore } from './tokens.js';
import { registerRoutes } from './routes.js';

export async function build(overrides = {}) {
  const dbPath = overrides.accountDb || CONFIG.ACCOUNT_DB || defaultAccountDb();
  const secret = overrides.secret || CONFIG.SESSION_SECRET || '';
  if (!secret) {
    // dev 回落：骨架阶段允许本机冒烟，但明确打警告（生产必须注入 IDP_SESSION_SECRET）。
    // eslint-disable-next-line no-console
    console.warn('[idp] WARN IDP_SESSION_SECRET 未设置，使用开发默认值；生产必须注入强随机密钥。');
  }
  const effectiveSecret = secret || 'dev-idp-secret-not-for-production';

  const accounts = new AccountStore(dbPath, { readOnly: CONFIG.ACCOUNT_DB_READONLY }).open();
  const codes = new CodeStore(CONFIG.CODE_TTL_MS);
  const sweepTimer = setInterval(() => codes.sweep(), 60_000);
  sweepTimer.unref?.();

  const app = Fastify({ logger: { level: CONFIG.LOG_LEVEL } });
  // 站点 token 端点支持 form-urlencoded / JSON / Basic：挂 form body 解析。
  // 骨架用手写解析避免引入 @fastify/formbody 依赖；Fastify 默认已解 JSON。
  app.addContentTypeParser(
    'application/x-www-form-urlencoded',
    { parseAs: 'string' },
    (_req, body, done) => {
      try { done(null, Object.fromEntries(new URLSearchParams(body))); }
      catch (e) { done(e, undefined); }
    }
  );
  registerRoutes(app, { accounts, codes, secret: effectiveSecret });
  await app.ready();
  app.decorate('closeAll', async () => {
    clearInterval(sweepTimer);
    accounts.close();
  });
  return app;
}

const isMain = process.argv[1] && import.meta.url === new URL(`file://${process.argv[1]}`).href;
if (isMain) {
  const app = await build();
  try {
    await app.listen({ host: CONFIG.HOST, port: CONFIG.PORT });
    // eslint-disable-next-line no-console
    console.log(`[idp] listening ${CONFIG.HOST}:${CONFIG.PORT} (issuer=${CONFIG.OAUTH_ISSUER})`);
  } catch (e) {
    // eslint-disable-next-line no-console
    console.error('[idp] listen failed', e);
    process.exitCode = 1;
  }
}
