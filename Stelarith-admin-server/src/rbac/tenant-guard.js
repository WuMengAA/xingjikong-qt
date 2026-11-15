// 跨租户 body 闸（2026-11-15 后端收口）。
// 为什么单独一层：Fastify 的 onRequest 阶段 req.body 还没解析（恒 undefined），
// rbac/middleware.js 里那道 TenantMiddleware 只能看见 query 的 schoolId；
// body 里显式声明的 schoolId 会静默溜过，再被 schoolOf() 对「人的身份」
// 改写成自己的 tenantId。不是越权写入，但违反「显式跨租户声明必须拒绝，
// 不能静默改写」的 fail-closed 口径（与 cloud/perms.js 无 claims 收口同法）。
// middleware.js / routes.js 是他线 WIP，按 AGENTS §2 不碰；只在装配层补这一道。

/** 纯函数，便于单测与反向验证。返回要抛的错误；null = 放行。 */
export function tenantGuard(req) {
  const id = req && req.identity;
  if (!id || id.tenantBypass || id.mode === 'none') return null;
  const b = req.body || {};
  const declared = b.schoolId ?? b.school_id ?? null;
  if (!declared) return null;
  if (String(declared) === String(id.tenantId)) return null;
  const e = new Error('跨租户访问被拒绝：body 里的 schoolId 与身份不符');
  e.statusCode = 403;
  return e;
}

/** 在 preHandler（body 已解析）装闸；必须在 app.ready() 前调用。 */
export function installTenantGuard(app) {
  app.addHook('preHandler', async (req) => {
    const e = tenantGuard(req);
    if (e) throw e;
  });
}
