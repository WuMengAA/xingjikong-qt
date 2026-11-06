// 账号适配层：迁移期只读对接 website 的 content/stelarith.db（唯一账号真源）。
// 对齐站点真源（不造第二套账号 / 不改写密码算法）：
//   - src/lib/server/db.ts:583  hashPassword(pw,salt)=crypto.scryptSync(pw,salt,64).toString('hex')
//   - src/lib/server/auth.ts:212 findUserByIdentifier 精确用户名 → lower(username) 恰中一条 →
//                               lower(email) 恰中一条；歧义/多命中一律 fail-closed
//   - src/lib/server/auth.ts:226 verifyLogin 停用(disabled)不可登录，pending 允许
//   - user_features.flags 是「星集控使用权及相关权利」现成落点（骨架只读透出）
//
// 迁移期设计：DB 以 readOnly 打开，服务不写 website 的 sessions 表 ⇒
// 令牌改由本服务用 HMAC 自签（自包含、可验签、无状态）。见 tokens.js。
// 未来账号库迁到独立 PG 时，只需替换本类（保持同一公开面），上层零改动。
import { DatabaseSync } from 'node:sqlite';
import crypto from 'node:crypto';
import fs from 'node:fs';

const SELECT_USER = `SELECT id, username, display_name, email, avatar, bio, role, status,
  password_hash, salt, verified, class_name, grade_name
  FROM users`;

export class AccountStore {
  /** @param {string} dbPath 绝对/相对路径；@param {{readOnly?:boolean}} opts */
  constructor(dbPath, opts = {}) {
    this.dbPath = dbPath;
    this.readOnly = opts.readOnly !== false;
    this.db = null;
  }

  open() {
    if (this.db) return this;
    if (!fs.existsSync(this.dbPath)) {
      throw new Error(`账号库不存在：${this.dbPath}（用 IDP_ACCOUNT_DB 指到 website/content/stelarith.db）`);
    }
    this.db = new DatabaseSync(this.dbPath, { readOnly: this.readOnly });
    return this;
  }

  close() {
    if (this.db) { try { this.db.close(); } catch { /* 已关 */ } this.db = null; }
  }

  _rowToUser(row) {
    if (!row) return null;
    return {
      id: row.id,
      username: row.username,
      displayName: row.display_name || row.username,
      email: row.email || '',
      avatar: row.avatar || '',
      role: row.role || 'user',
      status: row.status || 'active',
      verified: !!row.verified,
      className: row.class_name || '',
      gradeName: row.grade_name || '',
      passwordHash: row.password_hash || '',
      salt: row.salt || '',
    };
  }

  /** 与站点 findUserByIdentifier 同口径：精确 → 忽略大小写用户名 → 忽略大小写邮箱。 */
  findUserByIdentifier(identifier) {
    const id = String(identifier || '').trim();
    if (!id) return null;
    const exact = this.db.prepare(`${SELECT_USER} WHERE username = ?`).get(id);
    if (exact) return this._rowToUser(exact);
    const nameRows = this.db.prepare(`${SELECT_USER} WHERE lower(username) = lower(?)`).all(id);
    if (nameRows.length === 1) return this._rowToUser(nameRows[0]);
    const mailRows = this.db.prepare(`${SELECT_USER} WHERE lower(email) = lower(?)`).all(id);
    if (mailRows.length === 1) return this._rowToUser(mailRows[0]);
    // 命多条 = 重名/重复邮箱 ⇒ 拒绝（fail-closed），与站点一致。
    return null;
  }

  getUserById(id) {
    const row = this.db.prepare(`${SELECT_USER} WHERE id = ?`).get(id);
    return this._rowToUser(row);
  }

  /** scrypt 验密 + 停用判定；返回 user 或 null。 */
  verifyLogin(identifier, password) {
    const user = this.findUserByIdentifier(identifier);
    if (!user) return null;
    const hash = crypto.scryptSync(String(password ?? ''), String(user.salt), 64).toString('hex');
    // timingSafeEqual：长度不同直接 false，避免按长度提前返回泄露信息。
    const a = Buffer.from(hash, 'hex');
    const b = Buffer.from(String(user.passwordHash || ''), 'hex');
    if (a.length !== b.length || !crypto.timingSafeEqual(a, b)) return null;
    if (user.status === 'disabled') return null;
    // 不把 passwordHash/salt 往外带
    const { passwordHash, salt, ...safe } = user;
    return safe;
  }

  /** 读「星集控使用权及相关权利」：user_features.flags 是 JSON 串，坏数据回落空数组。 */
  entitlementsOf(uid) {
    try {
      const row = this.db.prepare('SELECT flags FROM user_features WHERE uid = ?').get(String(uid));
      if (!row || !row.flags) return [];
      const parsed = JSON.parse(String(row.flags));
      if (Array.isArray(parsed)) return parsed.filter((x) => typeof x === 'string');
      if (parsed && typeof parsed === 'object') return Object.keys(parsed).filter((k) => parsed[k]);
      return [];
    } catch {
      return [];
    }
  }
}
