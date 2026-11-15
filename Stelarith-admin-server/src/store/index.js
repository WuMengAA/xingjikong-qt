// createStore(): 选存储实现。裁决顺序（2026-11-14 用户点单「搭建完善数据库」）：
//   1. ADMIN_PG_DSN 配了且连上        -> PgStore + RedisState（原留的生产路，不变）
//   2. 否则                            -> SqliteStore 真持久化（★ 本批新增的默认后端）
//   3. SQLite 打不开                   -> MemoryStore 兜底（不阻塞启动，大声报出来）
//   4. STORE_STRICT=true 且真库连不上  -> 抛错拒绝启动（防「以为连了真库其实在内存」）
//
// ⚠️ 为什么默认从 MemoryStore 换成 SqliteStore：
//   内存实现进程一重启，设备/班级/申请/审计全部归零。它适合冒烟，不适合「数据库」。
//   node:sqlite 是 Node 内置（本机 v24.14.0 / SQLite 3.51.2 实测可用），零外部依赖，
//   与「单机即生产、不装 PG 服务」的既有裁决不冲突：PG 仍是生产可选项，SQLite 是默认真库。
//
// ⚠️ 配置项为什么不进 CONFIG：src/config.js 此刻是他线 WIP 脏文件（AGENTS §2 不碰）。
//   故本文件直接读 process.env，四个键：
//     ADMIN_DB_FILE       显式库文件路径；':memory:' = 纯内存
//     ADMIN_DB_DIR        库目录（默认 <admin-server>/data）
//     ADMIN_DB_DISABLE=1  强制退回 MemoryStore（应急开关）
//     ADMIN_DB_BACKUP_DIR 开发者后台热备份目录（默认 <admin-server>/data/backups）
//   待 config.js 收口后可把这几行搬进 CONFIG，行为不变。
//
// ⚠️ 测试隔离（不许测试数据污染真库）：以下两种情形自动用 ':memory:'
//     · process.env.NODE_TEST_CONTEXT 存在（node --test 的子进程）
//     · process.argv[1] 落在 tests/ 目录下（smoke.mjs / 各类 harness 直接跑）
//   生产入口是 src/server.js，不落这两种情形 => 真落盘。判据会被日志明确打出来，不静默。

import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { dirname, join, resolve, isAbsolute } from 'node:path';
import { CONFIG } from '../config.js';
import { MemoryStore } from './adapter.js';
import { PgStore } from './pg-adapter.js';
import { RedisState } from './redis-adapter.js';
import { SqliteStore } from './sqlite-adapter.js';

const HERE = dirname(fileURLToPath(import.meta.url));
const SERVER_ROOT = resolve(HERE, '..', '..');

/** 读取 PostgreSQL 六表 DDL（PgStore 用；SQLite 有自己的 sqlite-schema.sql）。 */
export function schemaSql() {
  return readFileSync(join(HERE, 'schema.sql'), 'utf8');
}

/** 默认库目录：<admin-server>/data（与 .gitignore 的 logs/ 同层，产物不入库）。 */
export function defaultDbDir() {
  return process.env.ADMIN_DB_DIR
    ? (isAbsolute(process.env.ADMIN_DB_DIR) ? process.env.ADMIN_DB_DIR : resolve(SERVER_ROOT, process.env.ADMIN_DB_DIR))
    : join(SERVER_ROOT, 'data');
}
/** 热备份目录：可由 ADMIN_DB_BACKUP_DIR 独立指定；默认 <dbDir>/backups。
 *  相对路径按 <admin-server> 根解析，和 defaultDbDir() 同口径。 */
export function defaultBackupDir() {
  const v = process.env.ADMIN_DB_BACKUP_DIR;
  if (!v) return join(defaultDbDir(), 'backups');
  return isAbsolute(v) ? v : resolve(SERVER_ROOT, v);
}

/** 是否处在「测试进程」上下文：是则用内存库，绝不碰真库。 */
function isTestProcess() {
  if (process.env.NODE_TEST_CONTEXT) return true;
  const a = String(process.argv[1] || '').split(String.fromCharCode(92)).join('/');
  return a.indexOf('/tests/') >= 0;
}

/** 解析本次要用的库文件路径。显式 env 优先，其次测试隔离，最后默认文件库。 */
export function resolveDbFile() {
  if (process.env.ADMIN_DB_FILE) return process.env.ADMIN_DB_FILE;
  if (isTestProcess()) return ':memory:';
  return join(defaultDbDir(), 'admin.db');
}

/**
 * 把审计事件方法从「实时态」拨回「结构化真库」。
 *
 * ⚠️ 为什么必须补这一层（本批新增真库后暴露的洞）：
 *   业务里 router/localgw/routes.js 写的是 `state.appendEvent / state.listEvents`，
 *   而 RedisState 只实现在线/心跳/黑名单三样，没有事件方法。一旦配了 ADMIN_REDIS_URL，
 *   state 被换成 RedisState ⇒ `state.appendEvent` 直接 TypeError，指令/规则/令牌审计全丢。
 *   这不是 Redis 的职责：审计要的是持久化，不是缓存。故委托给 store（SQLite 落库 /
 *   PG 由其适配器负责），既不丢事件，也不把审计塞进 Redis。
 *
 * 单独导出成纯函数是为了能单测：不必真起 Redis 就能证明委托方向正确。
 * @returns {object} 同一个 state 对象（就地补齐，避免改调用方持有的引用）
 */
export function delegateEventMethods(state, store) {
  if (!state || !store || state === store) return state;
  if (typeof store.appendEvent !== 'function' || typeof store.listEvents !== 'function') return state;
  state.appendEvent = (entry) => store.appendEvent(entry);
  state.listEvents = (limit) => store.listEvents(limit);
  return state;
}

/**
 * @returns {Promise<{store, state, backends, dbFile: string}>}
 */
export async function createStore({ log = () => {}, dbFile } = {}) {
  const backends = { db: 'memory', cache: 'memory' };
  // 结构化数据与实时态是两个独立职责：state 永远指向支持实时态的实现，
  // 不能把 PgStore 当 state 用（它刻意不实现 setOnline/blacklistToken）。
  const memStore = new MemoryStore();
  let store = memStore;
  let state = memStore;
  const file = dbFile || resolveDbFile();
  let chosen = 'memory';

  // ── ① PostgreSQL（原生产路，行为完全不变）──────────────────────────
  if (CONFIG.PG_DSN) {
    try {
      const pg = new PgStore(CONFIG.PG_DSN, schemaSql());
      await pg.init();
      store = pg; chosen = 'postgresql'; backends.db = 'postgresql';
      log('[store] PostgreSQL 已连接，六表 DDL 已就绪');
    } catch (e) {
      if (CONFIG.STORE_STRICT) throw new Error('PG 连接失败且 STORE_STRICT=1：' + e.message);
      log('[store] PG 连接失败（' + e.message + '），继续尝试 SQLite');
    }
  }

  // ── ② SQLite 真持久化（默认）──────────────────────────────────────
  // PG 已连上就不再叠 SQLite，避免两套结构化真源。
  if (chosen === 'memory' && process.env.ADMIN_DB_DISABLE !== '1') {
    try {
      const sq = new SqliteStore(file);
      await sq.init();
      store = sq; state = sq; chosen = 'sqlite'; backends.db = 'sqlite';
      log('[store] SQLite 已就绪：' + file
        + (file === ':memory:' ? '（测试隔离，内存）' : '（WAL，重启不丢）'));
    } catch (e) {
      if (CONFIG.STORE_STRICT) throw new Error('SQLite 打开失败且 STORE_STRICT=1：' + e.message);
      log('[store] SQLite 打开失败（' + e.message + '），降级为内存实现；数据重启即丢，需尽快修复');
    }
  } else if (chosen === 'memory') {
    log('[store] ADMIN_DB_DISABLE=1，按应急开关使用内存实现（数据重启即丢）');
  }

  // ── ③ Redis 实时态（可选，覆盖 state）──────────────────────────────
  if (CONFIG.REDIS_URL) {
    try {
      const redis = new RedisState(CONFIG.REDIS_URL);
      await redis.init();
      // Redis 只接管实时态；审计事件必须仍落到结构化真库（见 delegateEventMethods 注释）。
      delegateEventMethods(redis, store);
      state = redis; backends.cache = 'redis';
      log('[store] Redis 已连接，在线态/心跳/黑名单走 Redis；审计事件仍写 ' + chosen + ' 真库');
    } catch (e) {
      if (CONFIG.STORE_STRICT) throw new Error('Redis 连接失败且 STORE_STRICT=1：' + e.message);
      log('[store] Redis 连接失败（' + e.message + '），回落内存实现');
    }
  }

  return { store, state, backends, dbFile: file };
}
