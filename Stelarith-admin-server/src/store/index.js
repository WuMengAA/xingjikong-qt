// createStore(): 按裁决「PG/Redis 留接口、先不装服务」选择实现。
//   · 无 DSN / 连不上 → MemoryStore（默认，冒烟测试与本地开发）
//   · 有 DSN 且连上   → PgStore + RedisState（生产）
//   · STORE_STRICT=true 且连不上 → 抛错拒绝启动（防"以为连了真库其实在内存"的静默降级）
//
// ⚠️ 关键设计：连接失败**不阻塞启动**是刻意的 —— 用户 m07196「别造成瓶颈」。
//    生产环境真要强校验，显式开 ADMIN_STORE_STRICT=1。

import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { dirname, join } from 'node:path';
import { CONFIG } from '../config.js';
import { MemoryStore } from './adapter.js';
import { PgStore } from './pg-adapter.js';
import { RedisState } from './redis-adapter.js';

const HERE = dirname(fileURLToPath(import.meta.url));

/** 读取六表 DDL（PgStore 用；内存实现不需要）。 */
export function schemaSql() {
  return readFileSync(join(HERE, 'schema.sql'), 'utf8');
}

/**
 * @returns {Promise<{store: import('./adapter.js').StoreAdapter,
 *                    state: object,
 *                    backends: {db:string, cache:string}}>}
 */
export async function createStore({ log = () => {} } = {}) {
  const backends = { db: 'memory', cache: 'memory' };
  // 结构化数据（六表）与实时态（在线/心跳/黑名单）是**两个独立职责**：
  // 必须让 state 始终指向支持实时态的实现，不能把 PgStore 当 state 用 ——
  // PgStore 刻意不实现 setOnline/blacklistToken（那是缓存层的事），误当 state 会抛错。
  const memStore = new MemoryStore();
  let store = memStore;
  let state = memStore;

  if (CONFIG.PG_DSN) {
    try {
      const pg = new PgStore(CONFIG.PG_DSN, schemaSql());
      await pg.init();
      store = pg; backends.db = 'postgresql';
      log('[store] PostgreSQL 已连接，六表 DDL 已就绪');
    } catch (e) {
      if (CONFIG.STORE_STRICT) throw new Error(`PG 连接失败且 STORE_STRICT=1：${e.message}`);
      log(`[store] PG 连接失败（${e.message}），回落内存实现`);
    }
  }

  if (CONFIG.REDIS_URL) {
    try {
      const redis = new RedisState(CONFIG.REDIS_URL);
      await redis.init();
      state = redis; backends.cache = 'redis';
      log('[store] Redis 已连接，在线态/心跳/黑名单走 Redis');
    } catch (e) {
      if (CONFIG.STORE_STRICT) throw new Error(`Redis 连接失败且 STORE_STRICT=1：${e.message}`);
      log(`[store] Redis 连接失败（${e.message}），回落内存实现`);
    }
  }

  return { store, state, backends };
}
