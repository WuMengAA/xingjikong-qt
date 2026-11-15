-- 星集控 admin 后端 · 六表核心 schema（PostgreSQL）
--
-- 用户方案 m07138 的硬约束：「数据库里每张表都必须带上 school_id 和 class_id，
-- SQL 查询时 WHERE school_id = ? AND class_id = ? 是雷打不动的铁律」。
-- 本文件落地该约束：
--   · schools 是租户根，自身没有 school_id（它自己就是 school_id 的取值域）。
--   · 其余五张表一律带 school_id；classes/devices/user_scopes/automations 带 class_id。
--   · users 不带 class_id（老师可跨班），其可管班级经 user_scopes 关联 —— 这是"每张表
--     都带 class_id"的一个**如实例外**：把 class_id 塞进 users 会逼出"一个老师多行用户"
--     的畸形模型。权限判定始终 JOIN user_scopes 取作用域，见 rbac/scopes.js。
--   · 所有业务表建 (school_id, class_id) 复合索引，让铁律 WHERE 走索引而非全表扫。
--
-- ⚠️ 裁决 stack_strictness=骨架留接口：本机不装 PG 服务，本文件只作为「配置齐了即切真库」
--    的 DDL 契约（store/pg-adapter.js 启动时会执行它）。未配 DSN 时全走 MemoryStore，
--    业务代码零改动。

CREATE TABLE IF NOT EXISTS schools (
  id          TEXT PRIMARY KEY,                 -- = school_id
  name        TEXT NOT NULL,
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS classes (
  id          TEXT PRIMARY KEY,
  school_id   TEXT NOT NULL REFERENCES schools(id),
  class_id    TEXT NOT NULL,                    -- 业务班号（如 class_xlzx_2028_08）
  name        TEXT NOT NULL,
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (school_id, class_id)
);
CREATE INDEX IF NOT EXISTS idx_classes_tenant ON classes (school_id, class_id);

CREATE TABLE IF NOT EXISTS devices (
  id              TEXT PRIMARY KEY,            -- = uid
  school_id       TEXT NOT NULL REFERENCES schools(id),
  class_id        TEXT NOT NULL DEFAULT '',    -- 未分班为空串，不是 NULL（便于等值比较）
  name            TEXT NOT NULL DEFAULT '',
  mac             TEXT NOT NULL DEFAULT '',
  status          TEXT NOT NULL DEFAULT 'offline',   -- online | offline
  last_heartbeat  TIMESTAMPTZ,
  version         TEXT NOT NULL DEFAULT '',
  role            TEXT NOT NULL DEFAULT 'classroom',
  capabilities    JSONB NOT NULL DEFAULT '{}'::jsonb,
  created_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (school_id, id)
);
CREATE INDEX IF NOT EXISTS idx_devices_tenant ON devices (school_id, class_id);

CREATE TABLE IF NOT EXISTS users (
  id            TEXT PRIMARY KEY,
  school_id     TEXT NOT NULL REFERENCES schools(id),
  role          TEXT NOT NULL DEFAULT 'teacher',     -- admin | teacher | viewer
  name          TEXT NOT NULL DEFAULT '',
  password_hash TEXT NOT NULL DEFAULT '',
  created_at    TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_users_tenant ON users (school_id);

CREATE TABLE IF NOT EXISTS user_scopes (
  id          TEXT PRIMARY KEY,
  school_id   TEXT NOT NULL REFERENCES schools(id),
  class_id    TEXT NOT NULL,
  user_id     TEXT NOT NULL REFERENCES users(id),
  scopes      TEXT[] NOT NULL DEFAULT '{}',         -- 例 {device:view, device:command}
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (school_id, class_id, user_id)
);
CREATE INDEX IF NOT EXISTS idx_scopes_tenant ON user_scopes (school_id, class_id);

CREATE TABLE IF NOT EXISTS automations (
  id              TEXT PRIMARY KEY,
  school_id       TEXT NOT NULL REFERENCES schools(id),
  class_id        TEXT NOT NULL,
  name            TEXT NOT NULL DEFAULT '',
  cron_expression TEXT NOT NULL DEFAULT '',        -- 定时触发；空 = 纯条件触发
  trigger_kind    TEXT NOT NULL DEFAULT 'cron',   -- cron | condition
  condition       JSONB NOT NULL DEFAULT '{}'::jsonb,
  action_type     TEXT NOT NULL,                  -- 下发到被控端的 action 名
  payload         JSONB NOT NULL DEFAULT '{}'::jsonb,
  enabled         BOOLEAN NOT NULL DEFAULT true,
  last_run_at     TIMESTAMPTZ,
  created_at      TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_automations_tenant ON automations (school_id, class_id);

-- 班级创建申请（2026-11-13 · 四单点③）：审批流水 + 幂等键 + 绑定设备快照。
-- 每张业务表一律带 school_id（+ class_id），复合索引走 WHERE 铁律。
-- class_apply 的 class_id 是「申请要建的班」，不是设备当前归属；两者别混。
CREATE TABLE IF NOT EXISTS class_applies (
  id                  TEXT PRIMARY KEY,
  school_id           TEXT NOT NULL REFERENCES schools(id),
  class_id            TEXT NOT NULL,
  status              TEXT NOT NULL DEFAULT 'pending',       -- pending | approved | rejected | bound
  fields              JSONB NOT NULL DEFAULT '{}'::jsonb,
  stage_label         TEXT NOT NULL DEFAULT '',
  grade               INTEGER NOT NULL DEFAULT 0,           -- 0 = 算不出（不是一年级）
  admin_id            TEXT NOT NULL DEFAULT '',
  applicant           TEXT NOT NULL DEFAULT '',
  reason              TEXT NOT NULL DEFAULT '',
  contact             TEXT NOT NULL DEFAULT '',
  client_request_id   TEXT,                                -- POST 非幂等的业务补偿键
  created_by          TEXT NOT NULL DEFAULT '',
  created_at          TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at          TIMESTAMPTZ NOT NULL DEFAULT now(),
  review_note         TEXT NOT NULL DEFAULT '',
  reviewed_by         TEXT NOT NULL DEFAULT '',
  reviewed_at         TIMESTAMPTZ,
  bound_devices       TEXT[] NOT NULL DEFAULT '{}',
  UNIQUE (school_id, client_request_id)
);
CREATE INDEX IF NOT EXISTS idx_class_applies_tenant ON class_applies (school_id, class_id);
CREATE INDEX IF NOT EXISTS idx_class_applies_status ON class_applies (school_id, status);

-- 审计事件流水（2026-11-15 补：PG 后端此前 appendEvent 是空实现，配了 PG 就等于审计全丢）。
-- 与 SQLite 版 events 表同语义：seq 自增、payload 存整条事件、只留最近 20000 条。
CREATE TABLE IF NOT EXISTS events (
  seq         BIGSERIAL PRIMARY KEY,
  at          BIGINT NOT NULL,
  school_id   TEXT NOT NULL DEFAULT '',
  class_id    TEXT NOT NULL DEFAULT '',
  kind        TEXT NOT NULL DEFAULT '',
  payload     JSONB NOT NULL DEFAULT '{}'::jsonb
);
CREATE INDEX IF NOT EXISTS idx_events_at ON events (at DESC);
CREATE INDEX IF NOT EXISTS idx_events_tenant ON events (school_id, class_id);
CREATE INDEX IF NOT EXISTS idx_events_kind ON events (kind);
