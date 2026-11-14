-- 星集控 admin 后端 · SQLite 持久化 schema（node:sqlite，零外部依赖）
--
-- 与 PostgreSQL 版 src/store/schema.sql 的关系：**同一份 StoreAdapter 契约，方言各自的 DDL**。
-- 差异（如实登记，不假装一致）：
--   · TIMESTAMPTZ -> TEXT（ISO 8601 字符串）；JSONB / TEXT[] -> TEXT（存 JSON 文本，
--     由 SqliteStore 的 encode/decode 层还原成 JS 对象/数组，业务层看到的形状与 MemoryStore 一致）。
--   · BOOLEAN -> INTEGER 0/1，读出还原成 boolean。
--   · 主键改用 **含 school_id 的复合主键**，而不是 PG 版的裸 id PRIMARY KEY：
--     classes(school_id,class_id) / devices(school_id,id) / users(school_id,id) /
--     user_scopes(school_id,class_id,user_id) / automations(school_id,class_id,id) /
--     class_applies(school_id,id)。这样「同一 uid 可归属不同租户」与 MemoryStore 的分桶语义一致，
--     且每条 upsert 的 ON CONFLICT 目标唯一、天然带 school_id —— 租户铁律落到物理层。
--   · REFERENCES schools(id) 只作契约声明：SQLite 默认 PRAGMA foreign_keys=OFF，
--     不强制外键。原因：既有链路（gateway/auth.js、rest/routes.js）存在「先写设备后建学校」
--     的合法路径，强制 FK 会打断它。devHealth() 用 foreign_key_check 把孤儿行**报出来**，
--     由人决定修，而不是运行时静默拒写。PG 部署仍由 PG 自己的 FK 强制。
--
-- 审计与元数据两表为本批新增：
--   · events：统一事件流水（此前 appendEvent 在内存里，重启即丢，且 store/state 两边分裂）。
--   · schema_meta：schema 版本号，为后续迁移留单点。

CREATE TABLE IF NOT EXISTS schools (
  id          TEXT PRIMARY KEY,
  name        TEXT NOT NULL DEFAULT '',
  created_at  TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now'))
);

CREATE TABLE IF NOT EXISTS classes (
  school_id   TEXT NOT NULL REFERENCES schools(id),
  class_id    TEXT NOT NULL,
  id          TEXT NOT NULL,
  name        TEXT NOT NULL DEFAULT '',
  created_at  TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  PRIMARY KEY (school_id, class_id)
);
CREATE INDEX IF NOT EXISTS idx_classes_id ON classes(id);
CREATE INDEX IF NOT EXISTS idx_classes_tenant ON classes(school_id, class_id);

CREATE TABLE IF NOT EXISTS devices (
  school_id       TEXT NOT NULL REFERENCES schools(id),
  id              TEXT NOT NULL,
  class_id        TEXT NOT NULL DEFAULT '',          -- 未分班为空串，不是 NULL（等值比较）
  name            TEXT NOT NULL DEFAULT '',
  mac             TEXT NOT NULL DEFAULT '',
  status          TEXT NOT NULL DEFAULT 'offline',
  last_heartbeat  TEXT,
  version         TEXT NOT NULL DEFAULT '',
  role            TEXT NOT NULL DEFAULT 'classroom',
  capabilities    TEXT NOT NULL DEFAULT '{}',        -- JSON 文本
  created_at      TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  PRIMARY KEY (school_id, id)
);
CREATE INDEX IF NOT EXISTS idx_devices_tenant ON devices(school_id, class_id);
CREATE INDEX IF NOT EXISTS idx_devices_school_uid ON devices(school_id, id);

CREATE TABLE IF NOT EXISTS users (
  school_id     TEXT NOT NULL REFERENCES schools(id),
  id            TEXT NOT NULL,
  role          TEXT NOT NULL DEFAULT 'teacher',
  name          TEXT NOT NULL DEFAULT '',
  password_hash TEXT NOT NULL DEFAULT '',
  created_at    TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  PRIMARY KEY (school_id, id)
);
CREATE INDEX IF NOT EXISTS idx_users_tenant ON users(school_id);

CREATE TABLE IF NOT EXISTS user_scopes (
  school_id   TEXT NOT NULL,
  class_id    TEXT NOT NULL,
  user_id     TEXT NOT NULL,
  id          TEXT NOT NULL,
  scopes      TEXT NOT NULL DEFAULT '[]',           -- JSON 数组文本
  created_at  TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  PRIMARY KEY (school_id, class_id, user_id)
);
CREATE INDEX IF NOT EXISTS idx_scopes_tenant ON user_scopes(school_id, class_id);

CREATE TABLE IF NOT EXISTS automations (
  school_id       TEXT NOT NULL,
  class_id        TEXT NOT NULL,
  id              TEXT NOT NULL,
  name            TEXT NOT NULL DEFAULT '',
  cron_expression TEXT NOT NULL DEFAULT '',
  trigger_kind    TEXT NOT NULL DEFAULT 'cron',
  condition       TEXT NOT NULL DEFAULT '{}',
  action_type     TEXT NOT NULL,
  payload         TEXT NOT NULL DEFAULT '{}',
  enabled         INTEGER NOT NULL DEFAULT 1,
  last_run_at     TEXT,
  created_at      TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  PRIMARY KEY (school_id, class_id, id)
);
CREATE INDEX IF NOT EXISTS idx_automations_tenant ON automations(school_id, class_id);

CREATE TABLE IF NOT EXISTS class_applies (
  school_id           TEXT NOT NULL,
  id                  TEXT NOT NULL,
  class_id            TEXT NOT NULL,
  status              TEXT NOT NULL DEFAULT 'pending',
  fields              TEXT NOT NULL DEFAULT '{}',
  stage_label         TEXT NOT NULL DEFAULT '',
  grade               INTEGER NOT NULL DEFAULT 0,
  admin_id            TEXT NOT NULL DEFAULT '',
  applicant           TEXT NOT NULL DEFAULT '',
  reason              TEXT NOT NULL DEFAULT '',
  contact             TEXT NOT NULL DEFAULT '',
  client_request_id   TEXT,                          -- 可选幂等键；NULL 允许多个
  created_by          TEXT NOT NULL DEFAULT '',
  created_at          TEXT,
  updated_at          TEXT,
  review_note         TEXT NOT NULL DEFAULT '',
  reviewed_by         TEXT NOT NULL DEFAULT '',
  reviewed_at         TEXT,
  bound_devices       TEXT NOT NULL DEFAULT '[]',
  PRIMARY KEY (school_id, id),
  UNIQUE (school_id, client_request_id)
);
CREATE INDEX IF NOT EXISTS idx_class_applies_tenant ON class_applies(school_id, class_id);
CREATE INDEX IF NOT EXISTS idx_class_applies_status ON class_applies(school_id, status);
CREATE INDEX IF NOT EXISTS idx_class_applies_created ON class_applies(created_at DESC);

-- 统一事件流水：appendEvent 的所有调用方（router / localgw / scheduler / plans）都落到这里。
CREATE TABLE IF NOT EXISTS events (
  seq         INTEGER PRIMARY KEY AUTOINCREMENT,
  at          INTEGER NOT NULL,
  school_id   TEXT NOT NULL DEFAULT '',
  class_id    TEXT NOT NULL DEFAULT '',
  kind        TEXT NOT NULL DEFAULT '',
  payload     TEXT NOT NULL DEFAULT '{}'
);
CREATE INDEX IF NOT EXISTS idx_events_at ON events(at DESC);
CREATE INDEX IF NOT EXISTS idx_events_tenant ON events(school_id, class_id);
CREATE INDEX IF NOT EXISTS idx_events_kind ON events(kind);

CREATE TABLE IF NOT EXISTS schema_meta (
  key   TEXT PRIMARY KEY,
  value TEXT NOT NULL
);
INSERT OR IGNORE INTO schema_meta(key, value) VALUES ('schema_version', '1');
INSERT OR IGNORE INTO schema_meta(key, value) VALUES ('backend', 'sqlite');
INSERT OR IGNORE INTO schema_meta(key, value) VALUES ('created_at', strftime('%Y-%m-%dT%H:%M:%fZ','now'));
