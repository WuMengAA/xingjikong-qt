// 独立认证服务配置（模块评估期读一次，测试须先设 env 再动态 import）。
// 与 Stelarith-admin-server/src/config.js 同口径：常量在 import 时定死。
function int(name, def) {
  const v = Number(process.env[name]);
  return Number.isFinite(v) && v > 0 ? Math.floor(v) : def;
}
function str(name, def) {
  const v = process.env[name];
  return typeof v === 'string' && v ? v : def;
}

export const CONFIG = Object.freeze({
  // 本机默认 8861（避 8788 现役 / 8855 admin-server / 8090 website / 8851-8891 探针段）。
  // 生产由 CF ingress 把两个域名回源到此端口（见 docs/ 方案）。
  PORT: int('IDP_HTTP_PORT', 8861),
  HOST: str('IDP_HTTP_HOST', '127.0.0.1'),

  // 双域名职责（用户裁决）：oauth=授权端点，login=账号登录/注册 API。
  // 服务内不做 Host 硬分流（CF 可把两域名回源同一实例），靠路径区分：
  //   /oauth/*   ← oauth.245959623.xyz
  //   /api/auth/*← login.245959623.xyz
  OAUTH_ISSUER: str('IDP_OAUTH_ISSUER', 'https://oauth.245959623.xyz'),
  LOGIN_BASE: str('IDP_LOGIN_BASE', 'https://login.245959623.xyz'),

  // 账号真源：website 的 content/stelarith.db（迁移期只读对接，不复制第二套）。
  // 空 = 从本文件位置两级推到站点仓的 content/stelarith.db（开发期本地可读）。
  // 生产把服务单独部署时，用 IDP_ACCOUNT_DB 指过去即可。
  ACCOUNT_DB: str('IDP_ACCOUNT_DB', ''),
  ACCOUNT_DB_READONLY: true,

  // 会话令牌 HMAC 密钥。空则回落 dev 值并打警告（生产必须由环境注入）。
  SESSION_SECRET: str('IDP_SESSION_SECRET', ''),
  SESSION_TTL_MS: int('IDP_SESSION_TTL_MS', 30 * 24 * 60 * 60 * 1000),
  CODE_TTL_MS: int('IDP_CODE_TTL_MS', 5 * 60 * 1000),

  // 迁移期：账号「星集控使用权及相关权利」存于 website 的 user_features.flags（JSON 串）。
  // 骨架只读透出到 userinfo 的 entitlements 字段，权利清单/写入接口等点单。
  ENTITLEMENTS_SOURCE: str('IDP_ENTITLEMENTS_SOURCE', 'user_features'),

  LOG_LEVEL: str('IDP_LOG_LEVEL', 'info'),
});

/**
 * 默认账号库路径（开发期）：本文件在 <仓库根>/Stelarith-idp/src/，
 * 站点仓是 <仓库根> 的**兄弟目录** D:\Stelarith\Stelarith-website\stelarith，
 * 所以要上三级（src → Stelarith-idp → 仓库根 → D:\Stelarith）再进站点仓。
 * 实测：../../ 会错落到 <仓库根>/Stelarith-website/（不存在），../../../ 才对。
 */
export function defaultAccountDb() {
  return new URL('../../../Stelarith-website/stelarith/content/stelarith.db', import.meta.url).pathname
    .replace(/^\/([A-Za-z]:)/, '$1');
}
