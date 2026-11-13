// 存储适配器契约 + 内存实现（裁决 stack_strictness=骨架留接口）。
//
// 设计：业务代码只依赖 StoreAdapter 接口，不 import pg / ioredis。
//   · 本机（单机即生产、15GB、D 盘紧张）没装 PG/Redis 服务 → MemoryStore，
//     进程内可用、零外部依赖、冒烟测试跑得起来。
//   · 配了 ADMIN_PG_DSN 且能连上 → PgStore（schema.sql 自动建表）。
//   · 配了 ADMIN_REDIS_URL 且能连上 → RedisState（在线态/心跳/令牌黑名单）。
//   切换由 createStore() 决定，业务代码零改动 —— 这就是"留接口不造成瓶颈"。
//
// ⚠️ 铁律：所有查询方法**第一、二参数强制 schoolId / classId**。
//    内存实现同样把 (school_id, class_id) 作为复合键，不许出现"不传租户就查全表"的口子。

/** 抽象接口（文档性基类；JS 无编译期检查，但所有实现必须逐个方法对齐）。 */
export class StoreAdapter {
  // 六表（方法签名统一带 schoolId；classId 对不适用的表传 null）
  async listSchools() {}
  async getSchool(schoolId) {}
  async upsertSchool(row) {}
  async listClasses(schoolId) {}
  async getClass(schoolId, classId) {}
  async upsertClass(schoolId, row) {}
  async listDevices(schoolId, classId) {}
  async getDevice(schoolId, classId, uid) {}
  async upsertDevice(schoolId, classId, row) {}
  async listUsers(schoolId) {}
  async getUser(schoolId, userId) {}
  async upsertUser(schoolId, row) {}
  async listScopes(schoolId, classId, userId) {}
  async upsertScope(schoolId, classId, row) {}
  async listAutomations(schoolId, classId) {}
  async getAutomation(schoolId, classId, id) {}
  async upsertAutomation(schoolId, classId, row) {}
  // 班级创建申请（2026-11-13）
  async getClassApply(schoolId, id) {}
  async getClassApplyByIdem(schoolId, clientRequestId) {}
  async getClassApplyByClassId(schoolId, classId) {}
  async upsertClassApply(schoolId, classId, row) {}
  async bindDeviceToClass(schoolId, classId, uid) {}
  // 实时态
  async setOnline(uid, meta) {}
  async getOnline(uid) {}
  async listOnline() {}
  async setHeartbeat(uid, at) {}
  async getHeartbeat(uid) {}
  async blacklistToken(token, untilMs) {}
  async isTokenBlacklisted(token) {}
  // 审计
  async appendEvent(entry) {}
  async listEvents(limit) {}
  kind() { return 'abstract'; }
}

const key = (schoolId, classId) => `${schoolId}\u0000${classId ?? ''}`;

/** 内存实现：Map 分桶，键恒为 school_id + class_id。 */
export class MemoryStore extends StoreAdapter {
  constructor() {
    super();
    this.schools = new Map();
    this.classes = new Map();      // key -> Map(classId -> row)
    this.devices = new Map();      // key -> Map(uid -> row)
    this.users = new Map();        // schoolId -> Map(userId -> row)
    this.scopes = new Map();       // key -> Map(id -> row)
    this.automations = new Map();  // key -> Map(id -> row)
    this.online = new Map();       // uid -> meta（在线态是跨租户的运行时状态）
    this.heartbeat = new Map();    // uid -> ms
    this.blacklist = new Map();    // token -> untilMs
    this.events = [];
    this.applies = new Map();   // schoolId -> Map(applyId -> row)
  }
  bucket(map, schoolId, classId) {
    const k = key(schoolId, classId);
    if (!map.has(k)) map.set(k, new Map());
    return map.get(k);
  }
  tenantBucket(map, schoolId) {
    if (!map.has(schoolId)) map.set(schoolId, new Map());
    return map.get(schoolId);
  }

  async listSchools() { return [...this.schools.values()].map((r) => ({ ...r })); }
  async getSchool(schoolId) { const r = this.schools.get(schoolId); return r ? { ...r } : null; }
  async upsertSchool(row) { this.schools.set(row.id, { ...row }); return { ...row }; }

  async listClasses(schoolId) {
    return [...this.bucket(this.classes, schoolId, null).values()].map((r) => ({ ...r }));
  }
  async getClass(schoolId, classId) {
    const r = this.bucket(this.classes, schoolId, null).get(classId); return r ? { ...r } : null;
  }
  async upsertClass(schoolId, row) {
    this.bucket(this.classes, schoolId, null).set(row.class_id, { school_id: schoolId, ...row });
    return { school_id: schoolId, ...row };
  }

  async listDevices(schoolId, classId) {
    // classId 为 null/undefined = 查该校全部设备（仍需 schoolId，不许跨租户）
    if (classId == null || classId === '') {
      const out = [];
      for (const [k, m] of this.devices) if (k.startsWith(schoolId + '\u0000'))
        out.push(...[...m.values()].map((r) => ({ ...r })));
      return out;
    }
    return [...this.bucket(this.devices, schoolId, classId).values()].map((r) => ({ ...r }));
  }
  async getDevice(schoolId, classId, uid) {
    const r = this.bucket(this.devices, schoolId, classId).get(uid); return r ? { ...r } : null;
  }
  async upsertDevice(schoolId, classId, row) {
    this.bucket(this.devices, schoolId, classId).set(row.id, { school_id: schoolId, class_id: classId, ...row });
    return { school_id: schoolId, class_id: classId, ...row };
  }

  async listUsers(schoolId) {
    return [...this.tenantBucket(this.users, schoolId).values()].map((r) => ({ ...r }));
  }
  async getUser(schoolId, userId) {
    const r = this.tenantBucket(this.users, schoolId).get(userId); return r ? { ...r } : null;
  }
  async upsertUser(schoolId, row) {
    this.tenantBucket(this.users, schoolId).set(row.id, { school_id: schoolId, ...row });
    return { school_id: schoolId, ...row };
  }

  async listScopes(schoolId, classId, userId) {
    const all = [...this.bucket(this.scopes, schoolId, classId).values()];
    return all.filter((r) => userId == null || r.user_id === userId).map((r) => ({ ...r }));
  }
  async upsertScope(schoolId, classId, row) {
    this.bucket(this.scopes, schoolId, classId).set(row.id, { school_id: schoolId, class_id: classId, ...row });
    return { school_id: schoolId, class_id: classId, ...row };
  }

  async listAutomations(schoolId, classId) {
    return [...this.bucket(this.automations, schoolId, classId).values()].map((r) => ({ ...r }));
  }
  async getAutomation(schoolId, classId, id) {
    const r = this.bucket(this.automations, schoolId, classId).get(id); return r ? { ...r } : null;
  }
  async upsertAutomation(schoolId, classId, row) {
    this.bucket(this.automations, schoolId, classId).set(row.id, { school_id: schoolId, class_id: classId, ...row });
    return { school_id: schoolId, class_id: classId, ...row };
  }

  async listClassApplies(schoolId) {
    return [...this.bucket(this.applies, schoolId, null).values()].map((r) => ({ ...r }));
  }
  async getClassApply(schoolId, id) {
    const r = this.bucket(this.applies, schoolId, null).get(id); return r ? { ...r } : null;
  }
  async getClassApplyByIdem(schoolId, idem) {
    return [...this.bucket(this.applies, schoolId, null).values()]
      .find((r) => r.client_request_id === idem) || null;
  }
  async getClassApplyByClassId(schoolId, classId) {
    return [...this.bucket(this.applies, schoolId, null).values()]
      .filter((r) => r.class_id === classId).map((r) => ({ ...r }));
  }
  async upsertClassApply(schoolId, classId, row) {
    this.bucket(this.applies, schoolId, null).set(row.id, { school_id: schoolId, ...row });
    return { school_id: schoolId, ...row };
  }
  /** 绑定：该校已有设备只改 class_id（改绑），没有的按离线新登记。不跨校捞 uid。 */
  async bindDeviceToClass(schoolId, classId, uid) {
    let fromClass = null;
    for (const [k, m] of this.devices) {
      if (!k.startsWith(schoolId + '\u0000')) continue;
      if (m.has(uid)) { fromClass = k.slice(schoolId.length + 1); break; }
    }
    if (fromClass !== null) {
      const moved = fromClass !== classId;
      if (moved) {
        const d = this.bucket(this.devices, schoolId, fromClass).get(uid);
        this.bucket(this.devices, schoolId, fromClass).delete(uid);
        this.bucket(this.devices, schoolId, classId).set(uid, { ...d, class_id: classId });
      }
      return { created: false, uid, moved };
    }
    this.bucket(this.devices, schoolId, classId).set(uid, {
      school_id: schoolId, class_id: classId, id: uid, name: '', mac: '', status: 'offline',
      last_heartbeat: null, version: '', role: 'classroom', capabilities: {},
    });
    return { created: true, uid, moved: false };
  }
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
  async appendEvent(entry) { this.events.push({ at: Date.now(), ...entry }); if (this.events.length > 5000) this.events.shift(); }
  async listEvents(limit = 100) { return this.events.slice(-limit).map((e) => ({ ...e })); }
  kind() { return 'memory'; }
}
