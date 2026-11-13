// 班级创建申请 / 已创建绑定 · REST 薄壳（只做取参、鉴权、状态映射，业务在 class-apply/service.js）
//
// 与 src/rest/routes.js 的关系：那边是**脏文件（他线 WIP）**，本轮不碰；这里独立挂一组
// /api/class-applies 与 /api/class-bind 前缀，路径零冲突（Fastify find-my-way 静态优先于 :id）。
// schoolId 解析口径与 routes.js:14 schoolOf 逐字一致，单测守；那边将来若改口径必须同步这里。

import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { canAccess } from '../rbac/index.js';
import { ClassApplyService, httpStatusOf } from '../class-apply/service.js';

/** 与 routes.js:14 schoolOf 同口径：系统身份可显式指定，人的身份强制用自己的 tenantId。 */
export function resolveSchoolId(req) {
  const ident = req.identity;
  if (!ident || ident.tenantBypass)
    return String((req.query && req.query.schoolId) || (req.body && req.body.schoolId) || 'tn_default');
  return ident.tenantId;
}

function send(reply, r, created = false) {
  if (r.ok) {
    reply.code(created ? 201 : 200);
    return { ok: true, message: r.message, data: r.data };
  }
  reply.code(httpStatusOf(r.code));
  const out = { ok: false, code: r.code, message: r.message };
  if (r.errors) out.errors = r.errors;
  if (r.classId) out.classId = r.classId;
  if (r.existing) out.existing = r.existing;
  if (r.status) out.status = r.status;
  return out;
}

function denied(reply) { return send(reply, { ok: false, code: 'FORBIDDEN', message: '无班级写入权限' }); }
function gate(ident, schoolId, classId) {
  return canAccess(ident, classId || '', { tenantId: schoolId, scope: 'class:write' });
}

export async function registerClassApplyRoutes(app, { store }) {
  const svc = new ClassApplyService(store);

  // ④ 前端内容排查更迭：同源静态页，字段字典全部由 /fields 下发，不另抄一份。
  // 现有 Qt 前端（qml/Main.qml 等）此刻是他线 WIP 脏文件，按 AGENTS §2 不碰；
  // 这一页是「同一组 REST 端点」的可点前端，Qt 侧等 WIP 提交后再对接。
  // 放在 /api/public/ 前缀下 ⇒ middleware 免鉴权（页面里的 fetch 自带 Bearer）。
  const pagePath = fileURLToPath(new URL('../../public/class-apply.html', import.meta.url));
  app.get('/api/public/class-apply', async (req, reply) => {
    reply.type('text/html; charset=utf-8');
    return readFileSync(pagePath, 'utf8');
  });
  const actor = (req) => (req.identity && req.identity.uid) || '';
  const school = resolveSchoolId;

  // 录入依据：字段字典 / 学段 / 状态，前端据此渲染表单，不另抄一份说明。
  app.get('/api/class-applies/fields', async (req, reply) => {
    if (!gate(req.identity, school(req), '*')) return denied(reply);
    return send(reply, svc.fields());
  });

  app.get('/api/class-applies', async (req, reply) =>
    send(reply, await svc.list(school(req), req.query && req.query.status)));

  app.post('/api/class-applies', async (req, reply) => {
    const sid = school(req);
    if (!gate(req.identity, sid, '*')) return denied(reply);
    const r = await svc.submit(sid, req.body, actor(req));
    return send(reply, r, !!r.created);   // 只有真新建才 201；幂等命中是 200
  });

  app.get('/api/class-applies/:id', async (req, reply) =>
    send(reply, await svc.get(school(req), req.params.id)));

  app.post('/api/class-applies/:id/approve', async (req, reply) => {
    const sid = school(req);
    if (!gate(req.identity, sid, '*')) return denied(reply);
    return send(reply, await svc.approve(sid, req.params.id, actor(req)));
  });

  app.post('/api/class-applies/:id/reject', async (req, reply) => {
    const sid = school(req);
    if (!gate(req.identity, sid, '*')) return denied(reply);
    return send(reply, await svc.reject(sid, req.params.id, req.body, actor(req)));
  });

  app.post('/api/class-applies/:id/bind', async (req, reply) => {
    const sid = school(req);
    if (!gate(req.identity, sid, '*')) return denied(reply);
    return send(reply, await svc.bind(sid, req.params.id, req.body, actor(req)));
  });

  // 已创建绑定：下拉真源 + 把设备绑到一张已存在的班级表。
  app.get('/api/class-bind/classes', async (req, reply) =>
    send(reply, await svc.createdClasses(school(req))));

  app.post('/api/class-bind/:classId/devices', async (req, reply) => {
    const sid = school(req);
    if (!gate(req.identity, sid, req.params.classId)) return denied(reply);
    return send(reply, await svc.bindExisting(sid, req.params.classId, req.body, actor(req)));
  });
}