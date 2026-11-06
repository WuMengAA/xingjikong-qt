// 测试夹具：构造一个与 website 同结构的临时 SQLite 账号库（不碰生产库）。
// 表结构取自 content/stelarith.db 的 PRAGMA table_info 实测（见 README 方案）。
import { DatabaseSync } from 'node:sqlite';
import crypto from 'node:crypto';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';

export function hashPw(pw, salt) {
  return crypto.scryptSync(pw, salt, 64).toString('hex');
}

/** 建库并返回 {dir, dbPath, cleanup, testPassword, salt}。 */
export function makeFixture() {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'idp-fixture-'));
  const dbPath = path.join(dir, 'stelarith.db');
  const db = new DatabaseSync(dbPath);
  db.exec(`
    CREATE TABLE users (
      id INTEGER PRIMARY KEY, username TEXT, display_name TEXT, email TEXT, avatar TEXT,
      bio TEXT, role TEXT, status TEXT, password_hash TEXT, salt TEXT, created_at TEXT,
      updated_at TEXT, last_login_at TEXT, last_login_ip TEXT, login_count INTEGER,
      verified INTEGER, verify_token TEXT, verify_token_expires TEXT, class_name TEXT,
      grade_name TEXT, xp INTEGER, quota_bonus_bytes INTEGER
    );
    CREATE TABLE oauth_clients (
      id TEXT PRIMARY KEY, name TEXT, description TEXT, secret TEXT, redirect_uris TEXT,
      loopback INTEGER, scopes TEXT, default_scope TEXT, enabled INTEGER, builtin INTEGER,
      created_at TEXT, updated_at TEXT
    );
    CREATE TABLE user_features (uid TEXT, flags TEXT, updated_at TEXT, updated_by TEXT);
    CREATE TABLE user_class_bindings (uid TEXT, class_id TEXT, class_name TEXT,
      bound_by TEXT, created_at TEXT, school_id TEXT);
  `);

  const salt = 'a1b2c3d4e5f60718293a4b5c6d7e8f90';
  const testPassword = 'TestPass-2026';
  const goodHash = hashPw(testPassword, salt);
  const badHash = hashPw('other-password', salt);
  const insU = db.prepare(`INSERT INTO users (id,username,display_name,email,avatar,role,status,
      password_hash,salt,verified) VALUES (?,?,?,?,?,?,?,?,?,?)`);
  // 1: 正常管理员（含权利）；2/3: 同名两条 → 歧义 fail-closed；4: 停用；5: 待验证
  insU.run(1, 'WuMengAA', '吴梦', 'wumeng@example.com', 'https://cdn.example.com/a.png',
    'owner', 'active', goodHash, salt, 1);
  insU.run(2, 'DupCase', '重名甲', 'dup_a@example.com', '', 'user', 'active', goodHash, salt, 0);
  insU.run(3, 'dupcase', '重名乙', 'dup_b@example.com', '', 'user', 'active', goodHash, salt, 0);
  insU.run(4, 'disabled_user', '停用', '', '', 'user', 'disabled', goodHash, salt, 0);
  insU.run(5, 'pending_user', '待验证', '', '', 'user', 'pending', goodHash, salt, 0);

  const insC = db.prepare(`INSERT INTO oauth_clients (id,name,description,secret,
      redirect_uris,loopback,scopes,default_scope,enabled,builtin) VALUES (?,?,?,?,?,?,?,?,?,?)`);
  // 公开客户端（与生产 xingjikong_native 同形态）：secret 哨兵 + loopback
  insC.run('xingjikong_native', '星集控桌面端', 'native', 'PUBLIC', '[]', 1,
    '["cims","profile"]', 'cims', 1, 1);
  // 机密客户端（与生产 voicehub 同形态）：真实密钥 + 登记回拨地址
  insC.run('voicehub', 'VoiceHub', 'web', 'voicehub-secret-abc',
    '["https://voicehub.245959623.xyz/api/auth/oauth2/callback"]', 0,
    '["profile","email"]', 'profile', 1, 0);
  // 第二个公开客户端（与生产 xjk_device_public 同形态）：被控端账号绑定
  insC.run('xjk_device_public', '星集控被控端（账号绑定）', 'device', 'PUBLIC', '[]', 1,
    '["cims","profile"]', 'cims', 1, 1);
  // 停用客户端
  insC.run('revoked_app', '已停用', '', 'x', '[]', 0, '["profile"]', 'profile', 0, 0);

  db.prepare('INSERT INTO user_features (uid,flags,updated_at,updated_by) VALUES (?,?,?,?)')
    .run('1', JSON.stringify(['xingjikong:use', 'classroom:control']), '2026-11-06T00:00:00Z', 'fixture');
  db.close();

  return {
    dir, dbPath, testPassword, salt,
    cleanup() { try { fs.rmSync(dir, { recursive: true, force: true, maxRetries: 3 }); } catch { /* 忽略 */ } },
  };
}
