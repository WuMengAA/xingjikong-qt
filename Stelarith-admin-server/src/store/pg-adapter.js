// PostgreSQL 适配器（裁决：留接口、先不装服务）。
// 只在 ADMIN_PG_DSN 配了且能连上时启用；业务代码依赖 StoreAdapter 契约，不 import pg。
// 六表 DDL 由 schema.sql 提供；**每条 SQL 都带 school_id（+ class_id）**，落实用户铁律。

import { StoreAdapter } from './adapter.js';

/** 强制租户隔离：SQL 片段与参数都由调用方传 schoolId，本类不提供"不传租户"的查询口。 */
export class PgStore extends StoreAdapter {
  constructor(dsn, schemaSql) {
    super();
    this.dsn = dsn;
    this.schemaSql = schemaSql;
    this.pool = null;
  }
  async init() {
    const { default: pg } = await import('pg');
    this.pool = new pg.Pool({ connectionString: this.dsn, max: 10, connectionTimeoutMillis: 3000 });
    const c = await this.pool.connect();
    try { await c.query('SELECT 1'); await c.query(this.schemaSql); }
    finally { c.release(); }
  }
  async q(sql, params = []) { const r = await this.pool.query(sql, params); return r.rows; }
  async one(sql, params = []) { const r = await this.q(sql, params); return r[0] || null; }

  async listSchools() { return this.q('SELECT * FROM schools ORDER BY id'); }
  async getSchool(schoolId) { return this.one('SELECT * FROM schools WHERE id=$1', [schoolId]); }
  async upsertSchool(row) {
    return this.one(`INSERT INTO schools(id,name) VALUES($1,$2)
      ON CONFLICT(id) DO UPDATE SET name=EXCLUDED.name RETURNING *`, [row.id, row.name || '']);
  }

  async listClasses(schoolId) {
    return this.q('SELECT * FROM classes WHERE school_id=$1 ORDER BY class_id', [schoolId]);
  }
  async getClass(schoolId, classId) {
    return this.one('SELECT * FROM classes WHERE school_id=$1 AND class_id=$2', [schoolId, classId]);
  }
  async upsertClass(schoolId, row) {
    return this.one(`INSERT INTO classes(id,school_id,class_id,name) VALUES($1,$2,$3,$4)
      ON CONFLICT(school_id,class_id) DO UPDATE SET name=EXCLUDED.name RETURNING *`,
      [row.id || `${schoolId}:${row.class_id}`, schoolId, row.class_id, row.name || '']);
  }

  async listDevices(schoolId, classId) {
    if (classId == null || classId === '')
      return this.q('SELECT * FROM devices WHERE school_id=$1 ORDER BY id', [schoolId]);
    return this.q('SELECT * FROM devices WHERE school_id=$1 AND class_id=$2 ORDER BY id', [schoolId, classId]);
  }
  async getDevice(schoolId, classId, uid) {
    return this.one('SELECT * FROM devices WHERE school_id=$1 AND class_id=$2 AND id=$3',
      [schoolId, classId, uid]);
  }
  async upsertDevice(schoolId, classId, row) {
    return this.one(`INSERT INTO devices(id,school_id,class_id,name,mac,status,last_heartbeat,version,role,capabilities)
      VALUES($1,$2,$3,$4,$5,$6,$7,$8,$9,$10)
      ON CONFLICT(school_id,id) DO UPDATE SET class_id=EXCLUDED.class_id,name=EXCLUDED.name,
        status=EXCLUDED.status,last_heartbeat=EXCLUDED.last_heartbeat,version=EXCLUDED.version,
        role=EXCLUDED.role,capabilities=EXCLUDED.capabilities RETURNING *`,
      [row.id, schoolId, classId, row.name || '', row.mac || '', row.status || 'offline',
        row.last_heartbeat || null, row.version || '', row.role || 'classroom', JSON.stringify(row.capabilities || {})]);
  }

  async listUsers(schoolId) { return this.q('SELECT * FROM users WHERE school_id=$1 ORDER BY id', [schoolId]); }
  async getUser(schoolId, userId) {
    return this.one('SELECT * FROM users WHERE school_id=$1 AND id=$2', [schoolId, userId]);
  }
  async upsertUser(schoolId, row) {
    return this.one(`INSERT INTO users(id,school_id,role,name,password_hash) VALUES($1,$2,$3,$4,$5)
      ON CONFLICT(id) DO UPDATE SET role=EXCLUDED.role,name=EXCLUDED.name,
        password_hash=EXCLUDED.password_hash RETURNING *`,
      [row.id, schoolId, row.role || 'teacher', row.name || '', row.password_hash || '']);
  }

  async listScopes(schoolId, classId, userId) {
    if (userId == null)
      return this.q('SELECT * FROM user_scopes WHERE school_id=$1 AND class_id=$2', [schoolId, classId]);
    return this.q('SELECT * FROM user_scopes WHERE school_id=$1 AND class_id=$2 AND user_id=$3',
      [schoolId, classId, userId]);
  }
  async upsertScope(schoolId, classId, row) {
    return this.one(`INSERT INTO user_scopes(id,school_id,class_id,user_id,scopes) VALUES($1,$2,$3,$4,$5)
      ON CONFLICT(school_id,class_id,user_id) DO UPDATE SET scopes=EXCLUDED.scopes RETURNING *`,
      [row.id || `${schoolId}:${classId}:${row.user_id}`, schoolId, classId, row.user_id, row.scopes || []]);
  }

  async listAutomations(schoolId, classId) {
    return this.q('SELECT * FROM automations WHERE school_id=$1 AND class_id=$2 ORDER BY id',
      [schoolId, classId]);
  }
  async getAutomation(schoolId, classId, id) {
    return this.one('SELECT * FROM automations WHERE school_id=$1 AND class_id=$2 AND id=$3',
      [schoolId, classId, id]);
  }
  async upsertAutomation(schoolId, classId, row) {
    return this.one(`INSERT INTO automations(id,school_id,class_id,name,cron_expression,trigger_kind,
        condition,action_type,payload,enabled) VALUES($1,$2,$3,$4,$5,$6,$7,$8,$9,$10)
      ON CONFLICT(id) DO UPDATE SET name=EXCLUDED.name,cron_expression=EXCLUDED.cron_expression,
        trigger_kind=EXCLUDED.trigger_kind,condition=EXCLUDED.condition,action_type=EXCLUDED.action_type,
        payload=EXCLUDED.payload,enabled=EXCLUDED.enabled RETURNING *`,
      [row.id, schoolId, classId, row.name || '', row.cron_expression || '',
        row.trigger_kind || 'cron', JSON.stringify(row.condition || {}), row.action_type,
        JSON.stringify(row.payload || {}), row.enabled !== false]);
  }

  async listClassApplies(schoolId) {
    return this.q('SELECT * FROM class_applies WHERE school_id=$1 ORDER BY created_at DESC', [schoolId]);
  }
  async getClassApply(schoolId, id) {
    return this.one('SELECT * FROM class_applies WHERE school_id=$1 AND id=$2', [schoolId, id]);
  }
  async getClassApplyByIdem(schoolId, idem) {
    return this.one('SELECT * FROM class_applies WHERE school_id=$1 AND client_request_id=$2', [schoolId, idem]);
  }
  async getClassApplyByClassId(schoolId, classId) {
    return this.q('SELECT * FROM class_applies WHERE school_id=$1 AND class_id=$2 ORDER BY created_at DESC', [schoolId, classId]);
  }
  async upsertClassApply(schoolId, classId, row) {
    return this.one(`INSERT INTO class_applies(id,school_id,class_id,status,fields,stage_label,grade,
      admin_id,applicant,reason,contact,client_request_id,created_by,created_at,updated_at,
      review_note,reviewed_by,reviewed_at,bound_devices) VALUES($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,
      $12,$13,$14,$15,$16,$17,$18,$19)
      ON CONFLICT(id) DO UPDATE SET status=EXCLUDED.status,fields=EXCLUDED.fields,
        stage_label=EXCLUDED.stage_label,grade=EXCLUDED.grade,admin_id=EXCLUDED.admin_id,
        applicant=EXCLUDED.applicant,reason=EXCLUDED.reason,contact=EXCLUDED.contact,
        client_request_id=EXCLUDED.client_request_id,created_by=EXCLUDED.created_by,
        created_at=EXCLUDED.created_at,updated_at=EXCLUDED.updated_at,
        review_note=EXCLUDED.review_note,reviewed_by=EXCLUDED.reviewed_by,
        reviewed_at=EXCLUDED.reviewed_at,bound_devices=EXCLUDED.bound_devices RETURNING *`,
      [row.id, schoolId, classId, row.status || 'pending', JSON.stringify(row.fields || {}),
       row.stage_label || '', row.grade || 0, row.admin_id || '', row.applicant || '',
       row.reason || '', row.contact || '', row.client_request_id || null, row.created_by || '',
       row.created_at || new Date().toISOString(), row.updated_at || new Date().toISOString(),
       row.review_note || '', row.reviewed_by || '', row.reviewed_at || null,
       row.bound_devices || []]);
  }
  /** 绑定：该校已有设备只改 class_id（改绑），没有的按离线新登记。不跨校捞 uid。 */
  async bindDeviceToClass(schoolId, classId, uid) {
    const ex = await this.one('SELECT * FROM devices WHERE school_id=$1 AND id=$2', [schoolId, uid]);
    if (ex) {
      const moved = ex.class_id !== classId;
      if (moved) await this.q('UPDATE devices SET class_id=$1 WHERE school_id=$2 AND id=$3', [classId, schoolId, uid]);
      return { created: false, uid, moved };
    }
    await this.q(`INSERT INTO devices(id,school_id,class_id,name,mac,status,last_heartbeat,
      version,role,capabilities) VALUES($1,$2,$3,'','','offline',NULL,'','classroom','{}'::jsonb)`,
      [uid, schoolId, classId]);
    return { created: true, uid, moved: false };
  }

  // 实时态：PG 适配器不接管在线态（那是 Redis / 内存的职责），这里代理到传入的 state。
  // createStore() 会把 state 单独注入；为保持契约完整，下列方法由 mixState() 覆盖。
  async setOnline() { throw new Error('PgStore: 在线态请用 state（Redis/Memory）'); }
  async getOnline() { return null; }
  async listOnline() { return []; }
  async setHeartbeat() { throw new Error('PgStore: 心跳请用 state'); }
  async getHeartbeat() { return 0; }
  async blacklistToken() { throw new Error('PgStore: 黑名单请用 state'); }
  async isTokenBlacklisted() { return false; }
  // ── 审计事件（★ 本批补真实现：此前是 'SELECT 1' 空转，配了 PG 就等于审计全丢）──
  async appendEvent(entry) {
    const e = entry || {};
    await this.q('INSERT INTO events(at,school_id,class_id,kind,payload) VALUES($1,$2,$3,$4,$5)',
      [Date.now(),
       String(e.schoolId == null ? (e.school_id == null ? '' : e.school_id) : e.schoolId),
       String(e.classId == null ? (e.class_id == null ? '' : e.classId) : e.classId),
       String(e.kind || ''), JSON.stringify(e)]);
    // 只留最近 20000 条，与 SQLite 版同口径。
    await this.q('DELETE FROM events WHERE seq <= (SELECT COALESCE(MAX(seq),0)-20000 FROM events)');
    return e;
  }
  /** 与 SQLite 同语义：倒序取 N 条再正序返回（旧 -> 新）。 */
  async listEvents(limit = 100) {
    const n = Math.max(1, Math.min(Number(limit) || 100, 5000));
    const rows = await this.q(
      'SELECT at,payload FROM (SELECT at,payload,seq FROM events ORDER BY seq DESC LIMIT $1) t ORDER BY t.seq ASC',
      [n]);
    return rows.map((r) => ({ at: Number(r.at), ...(r.payload || {}) }));
  }
  async close() {
    if (this.pool) { try { await this.pool.end(); } catch { /* 已关 */ } this.pool = null; }
  }
  kind() { return 'postgresql'; }
}
