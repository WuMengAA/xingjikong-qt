// 自动化调度引擎（用户方案模块④）
//
// 两类触发：
//   · 定时（cron）：每分钟比对一次所有 enabled 规则，命中则经 MessageRouter 下发指令。
//   · 条件（condition）：被控端上行的 `event` 里带指标（如 noise_db），
//     连续 N 次超阈值即触发（示例：3 次 80dB → 自动截图存证并上报）。
//
// ⚠️ 指令下发一律走 router.sendInstruction —— 调度器不直接碰 ws（分层：
//    scheduler 只定策略，router 负责路由，gateway 管连接）。
// ⚠️ 租户隔离：每条规则带 school_id/class_id，下发时原样带给 sendInstruction 做二次鉴权。

import { compileCron, minuteKey } from './cron.js';
import { CONFIG } from '../config.js';

export class AutomationEngine {
  constructor({ store, router, log = () => {} }) {
    this.store = store;
    this.router = router;
    this.log = log;
    this.compiled = new Map();     // id -> compiledCron
    this.lastRun = new Map();      // id -> minuteKey（防同一分钟重复触发）
    this.conditionState = new Map(); // `${id}:${uid}` -> {streak, lastAt}
    this.timer = null;
    this.stats = { cronFired: 0, conditionFired: 0, errors: 0 };
  }

  start() {
    if (this.timer) return;
    this.timer = setInterval(() => this.tick().catch((e) => {
      this.stats.errors += 1; this.log(`[scheduler] tick 异常：${e.message}`);
    }), CONFIG.SCHEDULER_TICK_MS);
    this.timer.unref?.();
    this.log(`[scheduler] 已启动，tick=${CONFIG.SCHEDULER_TICK_MS}ms`);
  }
  stop() { if (this.timer) { clearInterval(this.timer); this.timer = null; } }

  /** 编译/刷新规则缓存（规则被 REST 改动后调用）。 */
  compile(rule) {
    if (!rule.cron_expression) { this.compiled.delete(rule.id); return; }
    try { this.compiled.set(rule.id, compileCron(rule.cron_expression)); }
    catch (e) { this.log(`[scheduler] 规则 ${rule.id} cron 非法：${e.message}`); this.compiled.delete(rule.id); }
  }

  /** 每分钟一次的定时扫描。 */
  async tick(now = new Date()) {
    const key = minuteKey(now);
    // 遍历所有租户/班：从 store 拿全量规则（store 内部仍按租户分桶）
    const rules = await this.allRules();
    for (const r of rules) {
      if (r.enabled === false || r.trigger_kind !== 'cron') continue;
      const c = this.compiled.get(r.id) || (this.compile(r), this.compiled.get(r.id));
      if (!c || !c.matches(now)) continue;
      if (this.lastRun.get(r.id) === key) continue;
      this.lastRun.set(r.id, key);
      await this.fire(r, { source: 'cron', at: now.toISOString() });
    }
  }

  async allRules() {
    // MemoryStore 与 PgStore 都按 (schoolId,classId) 分桶；这里遍历所有已知租户。
    const out = [];
    for (const s of await this.store.listSchools()) {
      for (const c of await this.store.listClasses(s.id)) {
        out.push(...(await this.store.listAutomations(s.id, c.class_id)));
      }
      // 未挂到 classes 表的班（设备自报 classCode）也要扫
      const devs = await this.store.listDevices(s.id, null);
      for (const cid of new Set(devs.map((d) => d.class_id).filter(Boolean))) {
        if (!out.some((r) => r.school_id === s.id && r.class_id === cid))
          out.push(...(await this.store.listAutomations(s.id, cid)));
      }
    }
    return out;
  }

  /** 触发一条规则：经路由总线向该班下发指令（系统身份，租户由规则自身钉死）。 */
  async fire(rule, meta = {}) {
    const ident = { uid: null, tenantId: rule.school_id, scopes: null, tenantBypass: true, mode: 'system' };
    const res = await this.router.sendInstruction(ident, {
      schoolId: rule.school_id, classId: rule.class_id,
      action: rule.action_type, params: rule.payload || {},
    });
    this.stats.cronFired += (rule.trigger_kind === 'cron' ? 1 : 0);
    this.stats.conditionFired += (rule.trigger_kind === 'condition' ? 1 : 0);
    await this.store.appendEvent({
      kind: 'automation', ruleId: rule.id, source: meta.source || 'cron',
      action: rule.action_type, sent: res.sent, schoolId: rule.school_id, classId: rule.class_id,
    });
    this.log(`[scheduler] 规则 ${rule.id}(${rule.trigger_kind}) 触发 action=${rule.action_type} → ${res.sent} 台`);
    return res;
  }

  /**
   * 条件触发：被控端上行 event 时由 server 调用。
   * @param {{uid:string, schoolId:string, classId:string, type:string, value:number}} sample
   */
  async onSample(sample) {
    const rules = await this.store.listAutomations(sample.schoolId, sample.classId);
    for (const r of rules) {
      if (r.enabled === false || r.trigger_kind !== 'condition') continue;
      const c = r.condition || {};
      if (c.metric && c.metric !== sample.type) continue;
      const threshold = Number(c.threshold ?? 80);
      const need = Number(c.consecutive ?? 3);
      const k = `${r.id}:${sample.uid}`;
      const s = this.conditionState.get(k) || { streak: 0, lastAt: 0 };
      s.streak = Number(sample.value) >= threshold ? s.streak + 1 : 0;
      s.lastAt = Date.now();
      this.conditionState.set(k, s);
      if (s.streak >= need) {
        s.streak = 0;
        await this.fire({ ...r, action_type: r.action_type, payload: { ...(r.payload || {}), trigger: sample } },
          { source: 'condition' });
      }
    }
  }

  statsSnapshot() { return { ...this.stats, compiled: this.compiled.size }; }
}
