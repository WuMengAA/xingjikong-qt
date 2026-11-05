// 连接注册表（用户方案模块①「在内存/Redis 中维护两个 Map」）
//
//   agentMap : uid -> ws           被控端连接（一个 uid 只允许一条活连接）
//   adminMap : userId -> Set(ws)   管理端连接（一个人可多端登录）
//
// 状态隔离：每条被控端连接都记 school_id / class_id（取自 register 载荷或票据），
// 路由下行按 (school_id, class_id) 查设备，绝不遍历全表。
// ⚠️ 顶替旧连接是**有意**的：设备断电重连会带同一个 uid，若保留旧的僵尸 ws，
//    指令会发进一条已经死掉的 socket（现役吃过这个亏）。

export class ConnectionRegistry {
  constructor({ state, log = () => {} } = {}) {
    this.state = state || null;
    this.log = log;
    this.agentMap = new Map();   // uid -> {ws, uid, schoolId, classId, mode, version, caps, authedAt}
    this.adminMap = new Map();   // userId -> Set<ws>
    this.adminMeta = new WeakMap();  // ws -> {ident, authedAt}
  }

  // ── 被控端 ──────────────────────────────────────────────────────────
  addAgent(uid, ws, meta) {
    const prev = this.agentMap.get(uid);
    if (prev && prev.ws !== ws) {
      this.log(`[gateway] uid=${uid} 顶替旧连接（重连）`);
      try { prev.ws.close(4000, 'replaced by new connection'); } catch { /* 已断 */ }
    }
    const rec = {
      ws, uid, schoolId: meta.schoolId || '', classId: meta.classId || '',
      mode: meta.mode || 'static', version: meta.version || '', caps: meta.caps || null,
      authedAt: Date.now(),
    };
    this.agentMap.set(uid, rec);
    ws.__agent = rec;
    if (this.state) this.state.setOnline(uid, {
      schoolId: rec.schoolId, classId: rec.classId, version: rec.version, at: rec.authedAt,
    });
    return rec;
  }
  removeAgent(uid, ws) {
    const rec = this.agentMap.get(uid);
    if (!rec || (ws && rec.ws !== ws)) return false;   // 防旧连接下线误删新连接
    this.agentMap.delete(uid);
    if (this.state) this.state.setOnline(uid, null);
    return true;
  }
  getAgent(uid) { return this.agentMap.get(uid) || null; }
  listAgents({ schoolId, classId } = {}) {
    const out = [];
    for (const rec of this.agentMap.values()) {
      if (schoolId && rec.schoolId !== schoolId) continue;
      if (classId != null && classId !== '' && rec.classId !== classId) continue;
      out.push(rec);
    }
    return out;
  }
  agentCount() { return this.agentMap.size; }

  // ── 管理端 ──────────────────────────────────────────────────────────
  addAdmin(ident, ws) {
    const key = ident.uid || (ident.tenantBypass ? '__system__' : '__ticket__');
    if (!this.adminMap.has(key)) this.adminMap.set(key, new Set());
    this.adminMap.get(key).add(ws);
    this.adminMeta.set(ws, { ident, key, authedAt: Date.now() });
    ws.__adminKey = key;
  }
  removeAdmin(ws) {
    const m = this.adminMeta.get(ws);
    if (!m) return;
    const set = this.adminMap.get(m.key);
    if (set) { set.delete(ws); if (!set.size) this.adminMap.delete(m.key); }
    this.adminMeta.delete(ws);
  }
  listAdmins() {
    const out = [];
    for (const set of this.adminMap.values()) for (const ws of set) {
      const m = this.adminMeta.get(ws);
      if (m) out.push({ ws, ident: m.ident });
    }
    return out;
  }
  adminCount() { let n = 0; for (const s of this.adminMap.values()) n += s.size; return n; }

  /** 诊断快照（/health 与冒烟测试用）。 */
  snapshot() {
    return {
      agents: this.agentCount(), admins: this.adminCount(),
      agentList: this.listAgents().map((r) => ({ uid: r.uid, schoolId: r.schoolId, classId: r.classId })),
    };
  }
}
