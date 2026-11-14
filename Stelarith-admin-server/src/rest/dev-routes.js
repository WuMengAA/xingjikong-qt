// 开发者后台 REST 路由组（2026-11-14「搭建完善数据库和开发者后台」点单）。
//
// 独立一组 /api/dev/*，路径零冲突，不碰他线 WIP 的 src/rest/routes.js（AGENTS §2：
// 同一文件禁止两人同时开）。装配点在 server.js。
// ⚠️ 用户裁决（2026-11-14）：不需要 HTML 页面 —— 这组是**纯后端 API**，UI 由迁移中的
//    产品前端自行对接。故不提供任何静态页 / 前端资源，也不碰 public/ 目录。
//
// ★ 鉴权裁决：开发者后台能看 DDL、能跑只读 SQL、能备份 —— 这些能力**不属于老师**。
//   故全部端点一律要求 req.identity.tenantBypass（静态 ADMIN_TOKEN = 系统身份）。
//   JWT / 站点票据的人的身份一律 403，不给「按 tenantId 过滤一下就行」的松口子：
//   自由 SQL 一旦放行，租户过滤根本拦不住 SELECT * FROM users。
//
// ★ 只读裁决：SQL 端点只有查询，devQuery() 用四道闸（语法白名单 / query_only /
//   trusted_schema=OFF / 独立只读连接）兜底；备份是唯一会写文件的动作，且只写备份目录。
//
// 诚实边界：库文件本身仍可被本机上任何进程直接改写 —— 这是单机部署的物理事实，
//   本后台不假装提供了数据库级访问控制。要真正的多用户隔离需上 PG + 独立账号。

import { readdirSync, statSync } from 'node:fs';
import { join } from 'node:path';
import { defaultBackupDir } from '../store/index.js';

/** 唯一门禁：系统身份才能进开发者后台。返回 null 表示放行，否则返回错误对象。 */
function devGate(req, reply) {
  const id = req.identity;
  if (!id || !id.tenantBypass) {
    reply.code(403);
    return { ok: false, code: 'FORBIDDEN', message: '开发者后台只对系统身份开放（老师身份无权查看库结构与执行 SQL）' };
  }
  return null;
}

/** 把异常统一成回包，不把 SQLite 内部报错原样糊给前端（可能带路径）。 */
function fail(reply, e, code = 'DEV_ERROR') {
  reply.code(400);
  return { ok: false, code, message: String((e && e.message) || e) };
}

/** 记一条开发者后台自身的审计（不阻断主流程）。 */
async function audit(store, kind, extra) {
  try { if (store && store.appendEvent) await store.appendEvent({ kind: 'dev:' + kind, ...extra }); }
  catch { /* 审计失败不影响查询 */ }
}

export async function registerDevRoutes(app, ctx) {
  const { store, state, backends, dbFile } = ctx;
  const isSqlite = store && typeof store.devMeta === 'function';
  const noDb = (reply) => {
    reply.code(503);
    return { ok: false, code: 'NO_SQLITE_BACKEND', message: '当前后端不是 SQLite（backend='
      + (backends && backends.db) + '），开发者后台的数据库视图不可用；PG 部署请直接用 psql。' };
  };

  // ── 元信息 / 深健康（不依赖 SQLite 也能回答，方便排障「到底连上了没」）──
  app.get('/api/dev/status', async (req, reply) => {
    const g = devGate(req, reply); if (g) return g;
    return {
      ok: true, backend: backends && backends.db, cache: backends && backends.cache,
      dbFile: dbFile || '', sqlite: isSqlite,
      gateway: ctx.gateway ? ctx.gateway.snapshot() : null,
      stateKind: state && state.kind ? state.kind() : 'unknown',
      time: new Date().toISOString(),
    };
  });

  // ── 以下端点都要求真 SQLite 后端 ──
  app.get('/api/dev/meta', async (req, reply) => {
    const g = devGate(req, reply); if (g) return g;
    if (!isSqlite) return noDb(reply);
    try { return { ok: true, meta: store.devMeta() }; } catch (e) { return fail(reply, e); }
  });

  app.get('/api/dev/schema', async (req, reply) => {
    const g = devGate(req, reply); if (g) return g;
    if (!isSqlite) return noDb(reply);
    try { return { ok: true, schema: store.devSchema() }; } catch (e) { return fail(reply, e); }
  });

  app.get('/api/dev/stats', async (req, reply) => {
    const g = devGate(req, reply); if (g) return g;
    if (!isSqlite) return noDb(reply);
    try { return { ok: true, stats: store.devStats() }; } catch (e) { return fail(reply, e); }
  });

  app.get('/api/dev/health', async (req, reply) => {
    const g = devGate(req, reply); if (g) return g;
    if (!isSqlite) return noDb(reply);
    try { return { ok: true, health: store.devHealth() }; } catch (e) { return fail(reply, e); }
  });

  // ── 表浏览：表名白名单 + 强制租户参数（系统身份可指定 schoolId 看任一租户）──
  app.get('/api/dev/tables/:table', async (req, reply) => {
    const g = devGate(req, reply); if (g) return g;
    if (!isSqlite) return noDb(reply);
    try {
      const q = req.query || {};
      const out = store.devTable(String(req.params.table), {
        schoolId: q.schoolId != null ? String(q.schoolId) : null,
        classId: q.classId != null ? String(q.classId) : null,
        limit: q.limit != null ? Number(q.limit) : 100,
        offset: q.offset != null ? Number(q.offset) : 0,
      });
      return { ok: true, table: String(req.params.table), ...out };
    } catch (e) { return fail(reply, e); }
  });

  // ── 只读 SQL：单条 SELECT / WITH / EXPLAIN QUERY PLAN / VALUES，行数上限 ──
  app.post('/api/dev/query', async (req, reply) => {
    const g = devGate(req, reply); if (g) return g;
    if (!isSqlite) return noDb(reply);
    const b = req.body || {};
    try {
      const out = store.devQuery(b.sql, b.params || [], b.maxRows || 500);
      await audit(store, 'query', { sql: String(b.sql || '').slice(0, 200), rows: out.rowCount });
      return { ok: true, ...out };
    } catch (e) { return fail(reply, e, 'QUERY_REJECTED'); }
  });

  // ── 事件流水（按 kind / 租户过滤，带分桶统计）──
  app.get('/api/dev/events', async (req, reply) => {
    const g = devGate(req, reply); if (g) return g;
    if (!isSqlite) return noDb(reply);
    try {
      const q = req.query || {};
      return { ok: true, ...store.devEvents({
        limit: Number(q.limit) || 100,
        kind: q.kind ? String(q.kind) : null,
        schoolId: q.schoolId != null ? String(q.schoolId) : null,
      }) };
    } catch (e) { return fail(reply, e); }
  });

  // ── 在线热备份（唯一写动作：只写 data/backups 目录，不碰业务库）──
  app.post('/api/dev/backup', async (req, reply) => {
    const g = devGate(req, reply); if (g) return g;
    if (!isSqlite) return noDb(reply);
    try {
      const dir = (req.body && req.body.dir) ? String(req.body.dir) : defaultBackupDir();
      const out = store.devBackup(dir);
      await audit(store, 'backup', { path: out.path, bytes: out.sizeBytes });
      return { ok: true, backup: out, list: listBackups(dir) };
    } catch (e) { return fail(reply, e, 'BACKUP_FAILED'); }
  });

  app.get('/api/dev/backups', async (req, reply) => {
    const g = devGate(req, reply); if (g) return g;
    try { return { ok: true, dir: defaultBackupDir(), list: listBackups((req.query || {}).dir || defaultBackupDir()) }; }
    catch (e) { return fail(reply, e); }
  });
}

function listBackups(dir) {
  try {
    return readdirSync(String(dir)).filter((f) => f.endsWith('.db')).map((f) => ({
      file: f, sizeBytes: statSync(join(String(dir), f)).size,
    })).sort((a, b) => a.file < b.file ? 1 : -1);
  } catch { return []; }
}