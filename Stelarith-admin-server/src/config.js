// 全局配置（模块评估期读一次，测试要用动态 import + 先设 env）
// ⚠️ 与现役 Stelarith-cloud/src/config.js 同口径：常量在 import 时定死。
//    想在隔离实例里改端口/DB，必须在 import 本模块**之前**设好 process.env。

function int(name, def) {
  const v = Number(process.env[name]);
  return Number.isFinite(v) && v > 0 ? Math.floor(v) : def;
}
function str(name, def) {
  const v = process.env[name];
  return typeof v === 'string' && v ? v : def;
}
function bool(name, def) {
  const v = process.env[name];
  if (v === undefined || v === '') return def;
  return /^(1|true|yes|on)$/i.test(v);
}

export const CONFIG = Object.freeze({
  // ── HTTP / WS ──────────────────────────────────────────────────────────
  // 与现役生产 8788（control.245959623.xyz 回源）分开，并存不切流。
  // ⚠️ 本机实测：8790 落在 Windows/沙箱的 TCP 排除段，bind 报 EACCES；8851+ 可绑。
  //    故默认取 8855（本机冒烟可用）；生产部署用 ADMIN_HTTP_PORT 覆盖成规划端口即可，
  //    端口是配置项不是协议的一部分，不造成迁移瓶颈。
  PORT: int('ADMIN_HTTP_PORT', 8855),
  HOST: str('ADMIN_HTTP_HOST', '127.0.0.1'),
  PATH_AGENT: str('ADMIN_WS_AGENT', '/ws/agent'),   // 现役被控端协议，必须兼容
  PATH_ADMIN: str('ADMIN_WS_ADMIN', '/ws/admin'),   // 新管理端，自定
  MAX_PAYLOAD: int('ADMIN_MAX_PAYLOAD', 4 * 1024 * 1024),

  // ── 鉴权 ──────────────────────────────────────────────────────────────
  // 被控端静态令牌：与现役 CLOUD_WS_TOKEN 同源（被控端 STE_QT_WS_TOKEN）。
  // 默认 dev 值仅为本地冒烟；生产必须由环境注入强随机值。
  AGENT_TOKEN: str('ADMIN_AGENT_TOKEN', str('CLOUD_WS_TOKEN', 'dev-admin-agent-token')),
  // 管理端静态令牌（桌面端 admin 守得住密钥）。
  ADMIN_TOKEN: str('ADMIN_ADMIN_TOKEN', str('CLOUD_VIEWER_TOKEN', 'dev-admin-viewer-token')),
  // 管理端 JWT HS256 密钥（用户方案「校验 JWT Token」）。空则只认静态令牌。
  JWT_SECRET: str('ADMIN_JWT_SECRET', ''),
  // 设备票校验：可注入 verifier（站点签的短票据），无则不认票、只认静态令牌。
  // 不放进下面 Object.freeze 的 CONFIG —— 它是运行期注入点，见 setTicketVerifier。

  // ── 心跳（用户方案：30s 没 ping 断开、标记离线、通知管理端）────────────
  HEARTBEAT_MS: int('ADMIN_HEARTBEAT_MS', 10000),
  HEARTBEAT_TIMEOUT_MS: int('ADMIN_HEARTBEAT_TIMEOUT_MS', 30000),
  HANDSHAKE_TIMEOUT_MS: int('ADMIN_HANDSHAKE_TIMEOUT_MS', 15000),
  HANDSHAKE_RATE_MAX: int('ADMIN_HANDSHAKE_RATE_MAX', 60),
  HANDSHAKE_RATE_WINDOW_MS: int('ADMIN_HANDSHAKE_RATE_WINDOW_MS', 60000),

  // ── 本地 API 网关短效令牌 ─────────────────────────────────────────────
  LOCAL_TOKEN_TTL_MS: int('ADMIN_LOCAL_TOKEN_TTL_MS', 10 * 60 * 1000),
  LOCAL_TOKEN_SECRET: str('ADMIN_LOCAL_TOKEN_SECRET', str('ADMIN_JWT_SECRET', 'dev-local-token-secret')),

  // ── 存储适配器（裁决：留接口、先不装服务）─────────────────────────────
  // 配了 DSN 且能连上才用真库；连不上静默回落内存实现（不阻塞启动）。
  PG_DSN: str('ADMIN_PG_DSN', ''),
  REDIS_URL: str('ADMIN_REDIS_URL', ''),
  STORE_STRICT: bool('ADMIN_STORE_STRICT', false),   // true = 连不上真库就拒绝启动

  // ── 更新日志（用户 m08463 第 1 项 / 裁决 changelog_target=两端都显示）───
  // 空 = 从 src/changelog.js 的位置两级推到根仓 Stelarith-cloud/（与现役 8788 同源）。
  // 生产部署若把后端单独搬走，用 ADMIN_OTA_DIR 指到 OTA 清单所在目录即可。
  OTA_DIR: str('ADMIN_OTA_DIR', ''),

  // ── 自动化调度 ────────────────────────────────────────────────────────
  SCHEDULER_TICK_MS: int('ADMIN_SCHEDULER_TICK_MS', 1000),

  LOG_LEVEL: str('ADMIN_LOG_LEVEL', 'info'),
});

/** 设备票校验器（运行期注入，不进 freeze 的 CONFIG）。无则票路径关闭。 */
let ticketVerifier = null;

export function setTicketVerifier(fn) {
  ticketVerifier = typeof fn === 'function' ? fn : null;
}
export function verifyAgentTicket(token, fingerprint) {
  if (!ticketVerifier) return { ok: false, reason: '未配置设备票校验器' };
  try { return ticketVerifier(token, fingerprint) || { ok: false, reason: '校验器返回空' }; }
  catch (e) { return { ok: false, reason: e.message }; }
}
