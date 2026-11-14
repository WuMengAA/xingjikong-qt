// SQLite 持久化适配器（node:sqlite 内置，零外部依赖）。
//
// 为什么是它：此前 createStore() 无 DSN 时全走 MemoryStore —— 进程一重启，设备/班级/
// 申请/审计全部归零。用户点单「搭建完善数据库」要一个真落盘、可查、可备份的库；
// 本机是单机即生产（15GB / D 盘紧张），装 PG 服务成本过高，而 node:sqlite 在 v24.14.0
// 实测可用（SQLite 3.51.2：WAL / RETURNING / 复合 ON CONFLICT / VACUUM INTO / 只读连接全通）。
// 于是「PG 留接口、SQLite 做默认真库、Memory 只作降级兜底」。
//
// 与 StoreAdapter 契约的关系：
//   · 六表方法签名逐字对齐 pg-adapter.js / adapter.js，业务代码零改动。
//   · 在线态 / 心跳 / 令牌黑名单 刻意留在内存（本来就不该跨重启存活：重启前在线的设备，
//     重启后并不在线；落盘反而制造幽灵在线）。只有 events 落库。
//   · JSON / 数组 / 布尔列由 enc()/dec() 还原成 JS 形状，业务层看到的与 MemoryStore 一致。
//
// devXxx() 方法给开发者后台用：只读、带租户隔离、SQL 查询走独立只读连接 + query_only。

import { DatabaseSync } from 'node:sqlite';
import { readFileSync, mkdirSync, statSync, existsSync } from 'node:fs';
import { dirname, join, resolve, basename } from 'node:path';
import { fileURLToPath } from 'node:url';
import { StoreAdapter } from './adapter.js';

const HERE = dirname(fileURLToPath(import.meta.url));
const SCHEMA_PATH = join(HERE, 'sqlite-schema.sql');
const nowIso = () => new Date().toISOString();

/** 值 -> JSON 文本。已是合法 JSON 的字符串不重复编码（防 upsert 回读行时双重转义）。 */
function enc(v, fallback) {
  if (v === undefined || v === null) return JSON.stringify(fallback);
  if (typeof v === 'string') {
    try { return JSON.stringify(JSON.parse(v)); }
    catch { return JSON.stringify(fallback); }
  }
  return JSON.stringify(v);
}
/** JSON 文本 -> 值。坏文本不抛，落兜底（库被手工改坏时控制台仍能开）。 */
function dec(s, fallback) {
  if (s === undefined || s === null) return fallback;
  try { return JSON.parse(s); } catch { return fallback; }
}

const JSON_COLS = Object.freeze({
  devices: { capabilities: () => ({}) },
  user_scopes: { scopes: () => ([]) },
  automations: { condition: () => ({}), payload: () => ({}) },
  class_applies: { fields: () => ({}), bound_devices: () => ([]) },
});
const BOOL_COLS = Object.freeze({ automations: ['enabled'] });

/** 开发者后台表白名单：哪张表带租户列 / 班级列。杜绝任意表名注入。 */
export const DEV_TABLES = Object.freeze({
  schools:       { label: '学校（租户根）', tenant: 'id',        class: null,       order: 'id' },
  classes:       { label: '班级',         tenant: 'school_id', class: 'class_id', order: 'class_id' },
  devices:       { label: '设备',         tenant: 'school_id', class: 'class_id', order: 'id' },
  users:         { label: '用户',         tenant: 'school_id', class: null,       order: 'id' },
  user_scopes:   { label: '权限作用域',    tenant: 'school_id', class: 'class_id', order: 'id' },
  automations:   { label: '自动化规则',    tenant: 'school_id', class: 'class_id', order: 'id' },
  class_applies: { label: '班级创建申请',  tenant: 'school_id', class: 'class_id', order: 'created_at DESC' },
  events:        { label: '事件流水',      tenant: 'school_id', class: 'class_id', order: 'seq DESC' },
  schema_meta:   { label: '元数据',       tenant: null,        class: null,       order: 'key' },
});

export class SqliteStore extends StoreAdapter {
  /** @param {string} file 数据库文件路径，或 ':memory:'（测试用）。 */
  constructor(file) {
    super();
    this.file = file;
    this.db = null;
    this.schemaVersion = 0;
    this.online = new Map();
    this.heartbeat = new Map();
    this.blacklist = new Map();
  }

  async init() {
    if (this.file !== ':memory:') mkdirSync(dirname(resolve(this.file)), { recursive: true });
    this.db = new DatabaseSync(this.file);
    // :memory: 不支持 WAL，失败可忽略；文件库开 WAL 让读写不互相阻塞。
    try { this.db.exec('PRAGMA journal_mode=WAL'); } catch { /* memory */ }
    this.db.exec('PRAGMA busy_timeout=5000');
    // 不强制 FK：既有链路存在「先登记设备、后建学校」的合法路径（gateway/auth.js）。
    // 孤儿行由 devHealth() 报出来给人看，而不是运行时静默拒写。PG 部署仍由 PG 自己的 FK 强制。
    this.db.exec('PRAGMA foreign_keys=OFF');
    this.db.exec(readFileSync(SCHEMA_PATH, 'utf8'));
    const v = this.db.prepare("SELECT value FROM schema_meta WHERE key='schema_version'").get();
    this.schemaVersion = Number(v && v.value || 1);
    return this;
  }

  // ── 内部小工具 ──
  // ⚠️ node:sqlite 返回的行是 **null-prototype 对象**（[Object: null prototype]）。
  //   它们能 JSON.stringify、能展开，但 `deepStrictEqual` 对普通字面量判不等、且没有
  //   hasOwnProperty。所有出向行统一浅拷贝成普通对象，杜绝这类隐性形状漂移。
  q(sql, ...params) { return this.db.prepare(sql).all(...params).map((r) => ({ ...r })); }
  one(sql, ...params) { const r = this.db.prepare(sql).get(...params); return r ? { ...r } : null; }
  run(sql, ...params) { return this.db.prepare(sql).run(...params); }
  decode(table, row) {
    if (!row) return row;
    const out = { ...row };
    const jm = JSON_COLS[table];
    if (jm) for (const [col, fb] of Object.entries(jm)) out[col] = dec(out[col], fb());
    for (const col of BOOL_COLS[table] || []) out[col] = !!out[col];
    return out;
  }
  decodeAll(table, rows) { return rows.map((r) => this.decode(table, r)); }
  rawDb() { return this.db; }

  // ── schools ──
  async listSchools() { return this.q('SELECT * FROM schools ORDER BY id'); }
  async getSchool(schoolId) { return this.one('SELECT * FROM schools WHERE id=?', String(schoolId)); }
  async upsertSchool(row) {
    return this.one('INSERT INTO schools(id,name) VALUES(?,?) ON CONFLICT(id) DO UPDATE SET name=excluded.name RETURNING *',
      String(row.id), String(row.name || ''));
  }

  // ── classes ──
  async listClasses(schoolId) {
    return this.q('SELECT * FROM classes WHERE school_id=? ORDER BY class_id', String(schoolId));
  }
  async getClass(schoolId, classId) {
    return this.one('SELECT * FROM classes WHERE school_id=? AND class_id=?', String(schoolId), String(classId));
  }
  async upsertClass(schoolId, row) {
    return this.one('INSERT INTO classes(school_id,class_id,id,name) VALUES(?,?,?,?) ON CONFLICT(school_id,class_id) DO UPDATE SET id=excluded.id,name=excluded.name RETURNING *',
      String(schoolId), String(row.class_id), String(row.id || schoolId + ':' + row.class_id), String(row.name || ''));
  }

  // ── devices ──
  async listDevices(schoolId, classId) {
    if (classId == null || classId === '')
      return this.decodeAll('devices', this.q('SELECT * FROM devices WHERE school_id=? ORDER BY id', String(schoolId)));
    return this.decodeAll('devices', this.q('SELECT * FROM devices WHERE school_id=? AND class_id=? ORDER BY id',
      String(schoolId), String(classId)));
  }
  async getDevice(schoolId, classId, uid) {
    return this.decode('devices', this.one('SELECT * FROM devices WHERE school_id=? AND class_id=? AND id=?',
      String(schoolId), String(classId), String(uid)));
  }
  async upsertDevice(schoolId, classId, row) {
    const sql = 'INSERT INTO devices(school_id,id,class_id,name,mac,status,last_heartbeat,version,role,capabilities) '
      + 'VALUES(?,?,?,?,?,?,?,?,?,?) ON CONFLICT(school_id,id) DO UPDATE SET class_id=excluded.class_id,'
      + 'name=excluded.name,mac=excluded.mac,status=excluded.status,last_heartbeat=excluded.last_heartbeat,'
      + 'version=excluded.version,role=excluded.role,capabilities=excluded.capabilities RETURNING *';
    return this.decode('devices', this.one(sql,
      String(schoolId), String(row.id), String(classId), String(row.name || ''), String(row.mac || ''),
      String(row.status || 'offline'), row.last_heartbeat == null ? null : row.last_heartbeat,
      String(row.version || ''), String(row.role || 'classroom'), enc(row.capabilities, {})));
  }

  // ── users ──
  async listUsers(schoolId) { return this.q('SELECT * FROM users WHERE school_id=? ORDER BY id', String(schoolId)); }
  async getUser(schoolId, userId) {
    return this.one('SELECT * FROM users WHERE school_id=? AND id=?', String(schoolId), String(userId));
  }
  async upsertUser(schoolId, row) {
    return this.one('INSERT INTO users(school_id,id,role,name,password_hash) VALUES(?,?,?,?,?) '
      + 'ON CONFLICT(school_id,id) DO UPDATE SET role=excluded.role,name=excluded.name,'
      + 'password_hash=excluded.password_hash RETURNING *',
      String(schoolId), String(row.id), String(row.role || 'teacher'), String(row.name || ''),
      String(row.password_hash || ''));
  }

  // ── user_scopes ──
  async listScopes(schoolId, classId, userId) {
    if (userId == null)
      return this.decodeAll('user_scopes', this.q('SELECT * FROM user_scopes WHERE school_id=? AND class_id=? ORDER BY id',
        String(schoolId), String(classId)));
    return this.decodeAll('user_scopes', this.q('SELECT * FROM user_scopes WHERE school_id=? AND class_id=? AND user_id=? ORDER BY id',
      String(schoolId), String(classId), String(userId)));
  }
  async upsertScope(schoolId, classId, row) {
    return this.decode('user_scopes', this.one(
      'INSERT INTO user_scopes(school_id,class_id,user_id,id,scopes) VALUES(?,?,?,?,?) '
      + 'ON CONFLICT(school_id,class_id,user_id) DO UPDATE SET id=excluded.id,scopes=excluded.scopes RETURNING *',
      String(schoolId), String(classId), String(row.user_id),
      String(row.id || schoolId + ':' + classId + ':' + row.user_id), enc(row.scopes, [])));
  }

  // ── automations ──
  async listAutomations(schoolId, classId) {
    return this.decodeAll('automations', this.q('SELECT * FROM automations WHERE school_id=? AND class_id=? ORDER BY id',
      String(schoolId), String(classId)));
  }
  async getAutomation(schoolId, classId, id) {
    return this.decode('automations', this.one('SELECT * FROM automations WHERE school_id=? AND class_id=? AND id=?',
      String(schoolId), String(classId), String(id)));
  }
  async upsertAutomation(schoolId, classId, row) {
    const sql = 'INSERT INTO automations(school_id,class_id,id,name,cron_expression,trigger_kind,'
      + 'condition,action_type,payload,enabled,last_run_at) VALUES(?,?,?,?,?,?,?,?,?,?,?) '
      + 'ON CONFLICT(school_id,class_id,id) DO UPDATE SET name=excluded.name,'
      + 'cron_expression=excluded.cron_expression,trigger_kind=excluded.trigger_kind,'
      + 'condition=excluded.condition,action_type=excluded.action_type,payload=excluded.payload,'
      + 'enabled=excluded.enabled RETURNING *';
    return this.decode('automations', this.one(sql,
      String(schoolId), String(classId), String(row.id), String(row.name || ''),
      String(row.cron_expression || ''), String(row.trigger_kind || 'cron'), enc(row.condition, {}),
      String(row.action_type || ''), enc(row.payload, {}), row.enabled === false ? 0 : 1,
      row.last_run_at == null ? null : row.last_run_at));
  }

  // ── class_applies ──
  async listClassApplies(schoolId) {
    return this.decodeAll('class_applies', this.q('SELECT * FROM class_applies WHERE school_id=? ORDER BY created_at DESC',
      String(schoolId)));
  }
  async getClassApply(schoolId, id) {
    return this.decode('class_applies', this.one('SELECT * FROM class_applies WHERE school_id=? AND id=?',
      String(schoolId), String(id)));
  }
  async getClassApplyByIdem(schoolId, idem) {
    if (idem == null || idem === '') return null;
    return this.decode('class_applies', this.one('SELECT * FROM class_applies WHERE school_id=? AND client_request_id=?',
      String(schoolId), String(idem)));
  }
  async getClassApplyByClassId(schoolId, classId) {
    return this.decodeAll('class_applies', this.q('SELECT * FROM class_applies WHERE school_id=? AND class_id=? ORDER BY created_at DESC',
      String(schoolId), String(classId)));
  }
  async upsertClassApply(schoolId, classId, row) {
    const sql = 'INSERT INTO class_applies(school_id,id,class_id,status,fields,stage_label,grade,'
      + 'admin_id,applicant,reason,contact,client_request_id,created_by,created_at,updated_at,'
      + 'review_note,reviewed_by,reviewed_at,bound_devices) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?) '
      + 'ON CONFLICT(school_id,id) DO UPDATE SET class_id=excluded.class_id,status=excluded.status,'
      + 'fields=excluded.fields,stage_label=excluded.stage_label,grade=excluded.grade,'
      + 'admin_id=excluded.admin_id,applicant=excluded.applicant,reason=excluded.reason,'
      + 'contact=excluded.contact,client_request_id=excluded.client_request_id,'
      + 'created_by=excluded.created_by,updated_at=excluded.updated_at,'
      + 'review_note=excluded.review_note,reviewed_by=excluded.reviewed_by,'
      + 'reviewed_at=excluded.reviewed_at,bound_devices=excluded.bound_devices RETURNING *';
    return this.decode('class_applies', this.one(sql,
      String(schoolId), String(row.id), String(classId), String(row.status || 'pending'),
      enc(row.fields, {}), String(row.stage_label || ''), Number(row.grade || 0),
      String(row.admin_id || ''), String(row.applicant || ''), String(row.reason || ''),
      String(row.contact || ''), row.client_request_id == null ? null : row.client_request_id,
      String(row.created_by || ''), String(row.created_at || nowIso()), String(row.updated_at || nowIso()),
      String(row.review_note || ''), String(row.reviewed_by || ''), row.reviewed_at == null ? null : row.reviewed_at,
      enc(row.bound_devices, [])));
  }
  async bindDeviceToClass(schoolId, classId, uid) {
    const ex = this.one('SELECT class_id FROM devices WHERE school_id=? AND id=?', String(schoolId), String(uid));
    if (ex) {
      const moved = ex.class_id !== String(classId);
      if (moved) this.run('UPDATE devices SET class_id=? WHERE school_id=? AND id=?', String(classId), String(schoolId), String(uid));
      return { created: false, uid, moved };
    }
    this.run("INSERT INTO devices(school_id,id,class_id,name,mac,status,last_heartbeat,version,role,capabilities) VALUES(?,?,?,'','','offline',NULL,'','classroom','{}')",
      String(schoolId), String(uid), String(classId));
    return { created: true, uid, moved: false };
  }

  // ── 实时态（内存，刻意不落盘）──
  async setOnline(uid, meta) { if (meta === null) this.online.delete(uid); else this.online.set(uid, { ...meta }); }
  async getOnline(uid) { const r = this.online.get(uid); return r ? { ...r } : null; }
  async listOnline() { return [...this.online.entries()].map(([uid, m]) => ({ uid, ...m })); }
  async setHeartbeat(uid, at) { this.heartbeat.set(uid, at); }
  async getHeartbeat(uid) { return this.heartbeat.get(uid) || 0; }
  async blacklistToken(token, untilMs) { this.blacklist.set(token, untilMs); }
  async isTokenBlacklisted(token) {
    const until = this.blacklist.get(token) || 0;
    if (until && until < Date.now()) { this.blacklist.delete(token); return false; }
    return until > 0;
  }

  // ── 审计事件（★ 落库，重启不丢）──
  async appendEvent(entry) {
    const e = entry || {};
    this.run('INSERT INTO events(at,school_id,class_id,kind,payload) VALUES(?,?,?,?,?)',
      Date.now(), String(e.schoolId == null ? (e.school_id == null ? '' : e.school_id) : e.schoolId),
      String(e.classId == null ? (e.class_id == null ? '' : e.class_id) : e.classId),
      String(e.kind || ''), JSON.stringify(e));
    // 只留最近 20000 条，防无限膨胀。
    this.run('DELETE FROM events WHERE seq <= (SELECT COALESCE(MAX(seq),0)-20000 FROM events)');
    return e;
  }
  /** 与 MemoryStore 同语义：返回最近 N 条，按发生顺序（旧 -> 新）。 */
  async listEvents(limit = 100) {
    const n = Math.max(1, Math.min(Number(limit) || 100, 5000));
    const rows = this.q('SELECT at,payload FROM (SELECT at,payload,seq FROM events ORDER BY seq DESC LIMIT ?) ORDER BY seq ASC', n);
    return rows.map((r) => ({ at: r.at, ...dec(r.payload, {}) }));
  }

  // ── 开发者后台诊断 ──
  devMeta() {
    return {
      backend: 'sqlite', file: this.file, schemaVersion: this.schemaVersion,
      sqliteVersion: (this.one('SELECT sqlite_version() v') || {}).v || '',
      journalMode: (this.one('PRAGMA journal_mode') || {}).journal_mode || '',
      tables: Object.entries(DEV_TABLES).map(([name, m]) => ({ name, ...m, rows: this.count(name) })),
    };
  }
  count(table) {
    if (!Object.hasOwn(DEV_TABLES, table)) throw new Error('未知表：' + table);
    return Number((this.one('SELECT COUNT(*) n FROM ' + table) || {}).n || 0);
  }
  devSchema() {
    const ddl = readFileSync(SCHEMA_PATH, 'utf8');
    const tables = this.q("SELECT name,sql FROM sqlite_master WHERE type='table' ORDER BY name").map((t) => ({
      name: t.name, sql: t.sql,
      columns: this.q('PRAGMA table_info(' + t.name + ')').map((c) => ({
        name: c.name, type: c.type, pk: !!c.pk, notnull: !!c.notnull, dflt: c.dflt_value,
      })),
      indexes: this.q('PRAGMA index_list(' + t.name + ')').map((i) => i.name),
    }));
    return { ddl, tables };
  }
  devStats() {
    const counts = {};
    for (const name of Object.keys(DEV_TABLES)) counts[name] = this.count(name);
    let sizeBytes = 0;
    if (this.file !== ':memory:' && existsSync(this.file)) sizeBytes = statSync(this.file).size;
    return {
      counts, sizeBytes,
      pageCount: Number((this.one('PRAGMA page_count') || {}).page_count || 0),
      pageSize: Number((this.one('PRAGMA page_size') || {}).page_size || 0),
      integrity: (this.one('PRAGMA integrity_check') || {}).integrity_check || 'unknown',
      freelistCount: Number((this.one('PRAGMA freelist_count') || {}).freelist_count || 0),
      journalMode: (this.one('PRAGMA journal_mode') || {}).journal_mode || '',
      schemaVersion: this.schemaVersion,
      eventsByKind: this.q('SELECT kind,COUNT(*) n FROM events GROUP BY kind ORDER BY n DESC'),
    };
  }
  /** 表浏览：白名单表名 + 强制租户隔离（人的身份永远只能看自己 tenantId）。 */
  devTable(name, opts) {
    const o = opts || {};
    if (!Object.hasOwn(DEV_TABLES, name)) throw new Error('未知表：' + name);
    const meta = DEV_TABLES[name];
    const where = [], params = [];
    if (meta.tenant && o.schoolId != null) { where.push(meta.tenant + '=?'); params.push(String(o.schoolId)); }
    if (meta.class && o.classId != null && o.classId !== '') { where.push(meta.class + '=?'); params.push(String(o.classId)); }
    const clause = where.length ? ' WHERE ' + where.join(' AND ') : '';
    const total = Number((this.one('SELECT COUNT(*) n FROM ' + name + clause, ...params) || {}).n || 0);
    const lim = Math.max(1, Math.min(Number(o.limit) || 100, 500));
    const off = Math.max(0, Number(o.offset) || 0);
    const dir = meta.order.indexOf('DESC') >= 0 ? 'DESC' : 'ASC';
    const ordCol = meta.order.split(' ')[0];
    const sql = 'SELECT * FROM ' + name + clause + ' ORDER BY ' + ordCol + ' ' + dir + ' LIMIT ? OFFSET ?';
    const rows = this.q(sql, ...params, lim, off).map((r) => this.decode(name, r));
    return {
      columns: rows.length ? Object.keys(rows[0]) : this.q('PRAGMA table_info(' + name + ')').map((c) => c.name),
      rows, total, limit: lim, offset: off, truncated: off + rows.length < total,
    };
  }
  /**
   * 只读 SQL：语法白名单 + query_only + trusted_schema=OFF + 独立只读连接，四道闸。
   * :memory: 无法跨连接共享，只能用主连接，此时由 query_only 担主闸。
   */
  devQuery(sqlText, params, maxRows) {
    const sql = String(sqlText || '').trim().replace(/;+\s*$/, '');
    if (!sql) throw new Error('SQL 不能为空');
    if (sql.indexOf(';') >= 0) throw new Error('只允许单条语句');
    if (!/^\s*(SELECT|WITH|EXPLAIN\s+QUERY\s+PLAN|VALUES)\b/i.test(sql))
      throw new Error('只允许只读查询（SELECT / WITH / EXPLAIN QUERY PLAN / VALUES）');
    if (/\b(INSERT|UPDATE|DELETE|REPLACE|CREATE|DROP|ALTER|ATTACH|DETACH|VACUUM|PRAGMA|REINDEX|load_extension|writable_schema)\b/i.test(sql))
      throw new Error('语句含被禁止的写操作或模式变更关键字');
    const cap = Math.max(1, Math.min(Number(maxRows) || 500, 1000));
    const t0 = Date.now();
    const useMain = this.file === ':memory:';
    let db = this.db, own = null;
    if (useMain) {
      this.db.exec('PRAGMA query_only=ON'); this.db.exec('PRAGMA trusted_schema=OFF');
    } else {
      own = new DatabaseSync(this.file, { readOnly: true });
      own.exec('PRAGMA query_only=ON'); own.exec('PRAGMA trusted_schema=OFF');
      db = own;
    }
    try {
      const st = db.prepare(sql);
      const args = Array.isArray(params) ? params : [];
      const cols = (st.columns ? st.columns() : []).map((c) => c.name || c.column);
      // 同上：归一成普通对象，避免 null-prototype 行泄漏到 API 消费者。
      const all = st.all(...args).map((r) => ({ ...r }));
      const rows = all.slice(0, cap);
      return {
        columns: cols.length ? cols : (rows.length ? Object.keys(rows[0]) : []),
        rows, rowCount: rows.length, total: all.length, truncated: all.length > cap,
        elapsedMs: Date.now() - t0, sql,
      };
    } finally {
      if (useMain) { this.db.exec('PRAGMA query_only=OFF'); this.db.exec('PRAGMA trusted_schema=ON'); }
      else if (own) own.close();
    }
  }
  devEvents(opts) {
    const o = opts || {};
    const n = Math.max(1, Math.min(Number(o.limit) || 100, 1000));
    const where = [], params = [];
    if (o.kind) { where.push('kind=?'); params.push(String(o.kind)); }
    if (o.schoolId != null) { where.push('school_id=?'); params.push(String(o.schoolId)); }
    const clause = where.length ? ' WHERE ' + where.join(' AND ') : '';
    const total = Number((this.one('SELECT COUNT(*) n FROM events' + clause, ...params) || {}).n || 0);
    const rows = this.q('SELECT seq,at,school_id,class_id,kind,payload FROM events' + clause + ' ORDER BY seq DESC LIMIT ?', ...params, n);
    return {
      total, byKind: this.q('SELECT kind,COUNT(*) n FROM events GROUP BY kind ORDER BY n DESC'),
      events: rows.map((r) => ({ seq: r.seq, at: r.at, ...dec(r.payload, {}) })),
    };
  }
  devHealth() {
    const integrity = (this.one('PRAGMA integrity_check') || {}).integrity_check || 'unknown';
    const fk = this.q('PRAGMA foreign_key_check');
    const warnings = [];
    if (integrity !== 'ok') warnings.push('integrity_check 不是 ok：' + integrity);
    for (const v of fk) warnings.push('孤儿行：' + v.table + ' 的 ' + v.fkid + ' 约束指向不存在的父行（rowid=' + v.rowid + '）');
    for (const t of ['classes', 'devices', 'users', 'class_applies', 'user_scopes', 'automations']) {
      const n = Number((this.one('SELECT COUNT(*) n FROM ' + t + ' d LEFT JOIN schools s ON s.id=d.school_id WHERE s.id IS NULL') || {}).n || 0);
      if (n) warnings.push(t + '：' + n + ' 行的 school_id 在 schools 表里没有对应学校');
    }
    return { ok: integrity === 'ok' && fk.length === 0 && warnings.length === 0, integrity, foreignKeyViolations: fk.length, warnings };
  }
  /** 在线热备份：VACUUM INTO 出一份一致快照，不锁业务写（WAL）。 */
  devBackup(dir) {
    const target = join(dir, 'admin-' + new Date().toISOString().replace(/[:.]/g, '-') + '.db');
    mkdirSync(dir, { recursive: true });
    this.db.exec("VACUUM INTO '" + target.replace(/'/g, "''") + "'");
    return { ok: true, path: target, sizeBytes: existsSync(target) ? statSync(target).size : 0, file: basename(target) };
  }
  close() { try { this.db.close(); } catch { /* 已关 */ } }
  kind() { return 'sqlite'; }
}