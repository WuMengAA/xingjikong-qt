// REST 路由骨架（用户方案「控制台的 REST API：增删改查设备、班级、用户」+ 六表）
//
// ⚠️ 铁律：每个 handler 的第一、二个业务参数恒为 schoolId / classId，
//    且 schoolId 必须来自 req.identity（Token 中间件已校验一致），**不许从 body 里
//    拿一个跨租户 id 就查**。classId 对不适用该表的资源传 null。
//    test-rbac-gate.mjs 会静态断言这些约束。

import { requireClassAccess, canAccess, filterDevices, maskDevice } from '../rbac/index.js';
import { mintLocalToken, verifyLocalToken } from '../localgw/index.js';
import { buildChangelog } from '../changelog.js';

/** 从请求里取 schoolId：系统身份可用 query/body 指定，人的身份强制用自己 tenantId。 */
function schoolOf(req, explicit) {
  const ident = req.identity;
  if (!ident.tenantBypass) return ident.tenantId;
  return String(explicit || req.query?.schoolId || req.body?.schoolId || 'tn_default');
}

export async function registerRoutes(app, { store, state, router, scheduler, gateway, CONFIG }) {
  // ── 健康 / 诊断（公开）─────────────────────────────────────────────
  app.get('/health', async () => ({
    ok: true, service: 'stelarith-admin-server',
    time: new Date().toISOString(),
    gateway: gateway.snapshot(),
    store: store.kind(),
  }));
  app.get('/api/public/health', async () => ({ ok: true }));

  // ── 更新日志（公开只读，用户 m08463 第 1 项）─────────────────────────
  // 与 /api/public/ota 同源：读同一份 Stelarith-cloud/ota-*.json，不造第二套真源。
  // 放在 /api/public/ 前缀下 ⇒ middleware.js:82 放行（不鉴权、不给身份），
  // 端点只读文件、不碰 store/identity，故不违反「每个 handler 先取 schoolId」铁律。
  app.get('/api/public/changelog', async (req) => {
    const q = req.query || {};
    return buildChangelog({
      dir: CONFIG.OTA_DIR || undefined,
      product: String(q.product || 'agent'),
      channel: String(q.channel || 'alpha'),
      limit: Number(q.limit) || 6,
    });
  });

  // ── schools（租户根，只有系统身份能建）────────────────────────────
  app.get('/api/schools', async (req) => ({ ok: true, schools: await store.listSchools() }));
  app.post('/api/schools', async (req, reply) => {
    if (!req.identity.tenantBypass) { reply.code(403); return { ok: false, code: 'FORBIDDEN', message: '只有系统身份能建学校' }; }
    const b = req.body || {};
    if (!b.id) { reply.code(400); return { ok: false, message: '缺 id' }; }
    return { ok: true, school: await store.upsertSchool({ id: String(b.id), name: String(b.name || '') }) };
  });

  // ── classes ───────────────────────────────────────────────────────
  app.get('/api/classes', async (req) => {
    const sid = schoolOf(req);
    return { ok: true, classes: await store.listClasses(sid) };
  });
  app.post('/api/classes', async (req, reply) => {
    const sid = schoolOf(req);
    const b = req.body || {};
    if (!b.class_id) { reply.code(400); return { ok: false, message: '缺 class_id' }; }
    if (!requireClassAccess(req.identity, sid, String(b.class_id), 'class:write')) {
      reply.code(403); return { ok: false, code: 'FORBIDDEN', message: '无该班写权限' };
    }
    return { ok: true, class: await store.upsertClass(sid, {
      id: String(b.id || `${sid}:${b.class_id}`), class_id: String(b.class_id), name: String(b.name || ''),
    }) };
  });

  // ── devices（强制 schoolId + classId 隔离）─────────────────────────
  app.get('/api/devices', async (req) => {
    const sid = schoolOf(req);
    const cid = req.query?.classId != null ? String(req.query.classId) : null;
    const all = await store.listDevices(sid, cid);
    const visible = filterDevices(req.identity, all).map((d) => maskDevice(req.identity, d));
    return { ok: true, devices: visible };
  });
  app.get('/api/devices/:uid', async (req, reply) => {
    const sid = schoolOf(req);
    const uid = String(req.params.uid);
    const all = await store.listDevices(sid, null);
    const d = all.find((x) => x.id === uid);
    if (!d) { reply.code(404); return { ok: false, message: '设备不存在' }; }
    if (!canAccess(req.identity, d.class_id, { tenantId: d.school_id, scope: 'device:view' })) {
      reply.code(403); return { ok: false, code: 'FORBIDDEN', message: '无该设备读权限' };
    }
    return { ok: true, device: maskDevice(req.identity, d) };
  });
  app.post('/api/devices', async (req, reply) => {
    const sid = schoolOf(req);
    const b = req.body || {};
    const cid = String(b.class_id || '');
    if (!b.id) { reply.code(400); return { ok: false, message: '缺 id' }; }
    if (!requireClassAccess(req.identity, sid, cid, 'device:write')) {
      reply.code(403); return { ok: false, code: 'FORBIDDEN', message: '无该班写权限' };
    }
    return { ok: true, device: await store.upsertDevice(sid, cid, {
      id: String(b.id), name: String(b.name || ''), mac: String(b.mac || ''),
      status: String(b.status || 'offline'), version: String(b.version || ''),
      role: String(b.role || 'classroom'), capabilities: b.capabilities || {},
    }) };
  });

  // ── users ─────────────────────────────────────────────────────────
  app.get('/api/users', async (req) => ({ ok: true, users: await store.listUsers(schoolOf(req)) }));
  app.post('/api/users', async (req, reply) => {
    const sid = schoolOf(req);
    const b = req.body || {};
    if (!b.id) { reply.code(400); return { ok: false, message: '缺 id' }; }
    return { ok: true, user: await store.upsertUser(sid, {
      id: String(b.id), role: String(b.role || 'teacher'),
      name: String(b.name || ''), password_hash: String(b.password_hash || ''),
    }) };
  });

  // ── user_scopes ───────────────────────────────────────────────────
  app.get('/api/scopes', async (req) => {
    const sid = schoolOf(req);
    const cid = String(req.query?.classId || '');
    return { ok: true, scopes: await store.listScopes(sid, cid, req.query?.userId ? String(req.query.userId) : null) };
  });
  app.post('/api/scopes', async (req, reply) => {
    const sid = schoolOf(req);
    const b = req.body || {};
    const cid = String(b.class_id || '');
    if (!b.user_id) { reply.code(400); return { ok: false, message: '缺 user_id' }; }
    return { ok: true, scope: await store.upsertScope(sid, cid, {
      id: String(b.id || `${sid}:${cid}:${b.user_id}`), user_id: String(b.user_id),
      scopes: Array.isArray(b.scopes) ? b.scopes : [],
    }) };
  });

  // ── automations ───────────────────────────────────────────────────
  app.get('/api/automations', async (req) => {
    const sid = schoolOf(req);
    const cid = String(req.query?.classId || '');
    return { ok: true, automations: await store.listAutomations(sid, cid) };
  });
  app.post('/api/automations', async (req, reply) => {
    const sid = schoolOf(req);
    const b = req.body || {};
    const cid = String(b.class_id || '');
    if (!b.id || !b.action_type) { reply.code(400); return { ok: false, message: '缺 id 或 action_type' }; }
    if (!requireClassAccess(req.identity, sid, cid, 'automation:write')) {
      reply.code(403); return { ok: false, code: 'FORBIDDEN', message: '无该班写权限' };
    }
    const row = await store.upsertAutomation(sid, cid, {
      id: String(b.id), name: String(b.name || ''),
      cron_expression: String(b.cron_expression || ''),
      trigger_kind: String(b.trigger_kind || 'cron'),
      condition: b.condition || {}, action_type: String(b.action_type),
      payload: b.payload || {}, enabled: b.enabled !== false,
    });
    scheduler?.compile(row);
    return { ok: true, automation: row };
  });

  // ── 指令下发（REST 等价入口，WS 走 router.sendInstruction）──────────
  app.post('/api/instructions', async (req, reply) => {
    const declared = req.body?.schoolId || req.body?.school_id || null;
    // ★ 人的身份：即便 TenantMiddleware 只看 query/顶层 schoolId，这里对 body 里
    //   声明的 schoolId 再判一次 —— 跨租户下发绝不能靠"调用方自觉"。
    if (declared && !req.identity.tenantBypass && String(declared) !== String(req.identity.tenantId)) {
      reply.code(403);
      return { ok: false, code: 'FORBIDDEN', message: '跨租户下发被拒绝：schoolId 与身份不符' };
    }
    const sid = schoolOf(req, declared);
    const b = req.body || {};
    const cid = String(b.classId || b.class_id || '');
    const res = await router.sendInstruction(req.identity, {
      uid: b.uid ? String(b.uid) : '', schoolId: sid, classId: cid,
      action: String(b.action || ''), params: b.params || {},
    });
    if (!res.ok) { reply.code(res.reason?.startsWith('越权') ? 403 : 404); return { ok: false, ...res }; }
    return { ok: true, ...res };
  });

  // ── 本地 API 网关：短效 Local Token ────────────────────────────────
  app.post('/api/local-token', async (req, reply) => {
    const b = req.body || {};
    const uid = String(b.uid || '');
    if (!uid) { reply.code(400); return { ok: false, message: '缺 uid' }; }
    // 只能给本租户、且自己有 command 权限的设备签
    const all = await store.listDevices(schoolOf(req), null);
    const d = all.find((x) => x.id === uid);
    if (!d) { reply.code(404); return { ok: false, message: '设备不存在' }; }
    if (!canAccess(req.identity, d.class_id, { tenantId: d.school_id, scope: 'device:command' })) {
      reply.code(403); return { ok: false, code: 'FORBIDDEN', message: '无该设备控制权限' };
    }
    const r = await mintLocalToken({
      uid, tenantId: d.school_id, classId: d.class_id,
      perms: Array.isArray(b.perms) ? b.perms : [], ttlMs: b.ttlMs, state,
    });
    return { ok: true, token: r.token, expiresAt: r.payload.exp, perms: r.payload.perms };
  });
  app.post('/api/local-token/verify', async (req) => {
    const b = req.body || {};
    return verifyLocalToken(b.token, { uid: b.uid, perm: b.perm });
  });

  // ── 事件流水 / 诊断 ───────────────────────────────────────────────
  app.get('/api/events', async (req) => ({ ok: true, events: await state.listEvents(Number(req.query?.limit) || 100) }));
}
