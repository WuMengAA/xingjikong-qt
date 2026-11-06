// 统一入口跳转（用户裁决「选项 2」，m12846 逐字「我选选项2」）
//
// 背景（已确认事实，勿凭记忆改）：
//   站点 D:/Stelarith/Stelarith-website/stelarith 已有生产可用的完整 OAuth2 授权服务器
//   （/oauth/authorize 内联登录+同意页、/oauth/token、/oauth/userinfo、/admin/login、/register），
//   但 Stelarith-website/stelarith/svelte.config.js 开着 csrf.checkOrigin，
//   .env 的 ORIGIN 是单值 —— 换 Host 提交表单必 403（实测三种组合全 403）。
//   所以 oauth.*/login.* 不做真反代，改为「门牌号」：浏览器导航 302 到 www 现役页面，
//   零站点改动、零 CSRF 风险，用户地址栏最终落在 www。
//
// 边界（刻意如此，不是遗漏）：
//   * 只处理「浏览器导航」：GET/HEAD 且 Accept 含 text/html。
//     JSON/API 调用（原生客户端换令牌、探活）一律不跳，保持本服务可直连。
//   * /health 与 /.well-known/* 永不跳 —— 前者是探活契约，后者必须由声明 issuer 的那台回答，
//     跳走会得到 www 的 404（www 没这两个端点）。
//   * 跳转目标恒为 https://www.<zone>，不跟随请求里的 Host，避免 Host 注入开放重定向。
//   * 只跳白名单路径前缀，未知路径原样放行（交后续路由 404），不做通配透传。

/** 跳转目标主机：统一入口唯一落点。刻意写死常量，不从请求推导。 */
export const PRIMARY_ORIGIN = 'https://www.245959623.xyz';

/** 永不跳转的路径（探活契约 + 发现文档）。 */
const NEVER_REDIRECT = ['/health', '/.well-known/'];

/** 每个入口域名的主页落点（根路径 → 站点现役页面）。 */
const ROOT_LANDING = {
  'oauth.245959623.xyz': '/oauth/authorize',
  'login.245959623.xyz': '/admin/login',
};

/** 允许透传到 www 同名路径的前缀（站点上真实存在的页面）。 */
const PASSTHROUGH_PREFIX = ['/oauth/', '/admin/', '/register', '/login'];

/**
 * 判断该请求是否该跳，返回绝对 URL；不跳返回 null。
 * 纯函数：无副作用、无 I/O，便于单测与反向验证。
 */
export function redirectTarget({ host, method, path, search, accept }) {
  const h = String(host || '').toLowerCase().split(':')[0];
  const m = String(method || 'GET').toUpperCase();
  const p = String(path || '/');
  const q = String(search || '');

  // 只跳浏览器导航；API / 探测请求一律放行
  if (m !== 'GET' && m !== 'HEAD') return null;
  if (!String(accept || '').toLowerCase().includes('text/html')) return null;
  for (const pre of NEVER_REDIRECT) {
    if (p === pre || p.startsWith(pre)) return null;
  }
  if (!Object.prototype.hasOwnProperty.call(ROOT_LANDING, h)) return null;

  // 根路径 → 该域名的固定落点
  if (p === '/' || p === '') return PRIMARY_ORIGIN + ROOT_LANDING[h] + q;

  // 站点上真实存在的同名页面 → 原样透传
  for (const pre of PASSTHROUGH_PREFIX) {
    if (p === pre || p.startsWith(pre)) return PRIMARY_ORIGIN + p + q;
  }

  // 其它路径不猜，交后续路由
  return null;
}
