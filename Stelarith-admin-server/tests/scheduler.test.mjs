// 自动化调度引擎单测：cron 解析 + 定时触发 + 条件触发（连续 N 次超阈值）
import test from 'node:test';
import assert from 'node:assert/strict';
import { compileCron, minuteKey } from '../src/scheduler/cron.js';
import { AutomationEngine } from '../src/scheduler/engine.js';
import { MemoryStore } from '../src/store/adapter.js';

test('cron：每分钟 / 每天 08:00 / 工作日 09:00 / 步进 */15', () => {
  const every = compileCron('* * * * *');
  assert.equal(every.matches(new Date(2026, 10, 5, 13, 47)), true);
  const d8 = compileCron('0 8 * * *');
  assert.equal(d8.matches(new Date(2026, 10, 5, 8, 0)), true);
  assert.equal(d8.matches(new Date(2026, 10, 5, 8, 1)), false);
  assert.equal(d8.matches(new Date(2026, 10, 5, 9, 0)), false);
  const work = compileCron('0 9 * * 1-5');
  assert.equal(work.matches(new Date(2026, 10, 2, 9, 0)), true);   // 2026-11-02 周一
  assert.equal(work.matches(new Date(2026, 10, 7, 9, 0)), false);  // 周六
  const step = compileCron('*/15 * * * *');
  assert.equal(step.matches(new Date(2026, 10, 5, 13, 30)), true);
  assert.equal(step.matches(new Date(2026, 10, 5, 13, 31)), false);
});

test('cron：非法表达式明确抛错（不静默）', () => {
  assert.throws(() => compileCron('* * *'), /5 段/);
  assert.throws(() => compileCron('99 * * * *'), /越界/);
  assert.throws(() => compileCron('*/0 * * * *'), /步进/);
});

test('minuteKey 同分钟去重', () => {
  const a = new Date(2026, 10, 5, 13, 47, 1);
  const b = new Date(2026, 10, 5, 13, 47, 59);
  assert.equal(minuteKey(a), minuteKey(b));
});

/** 造一个带一条定时规则的引擎，router 用桩记录下发。 */
async function engineWithRule(rule) {
  const store = new MemoryStore();
  await store.upsertSchool({ id: 'tn_default', name: '默认' });
  await store.upsertClass('tn_default', { class_id: 'class-01', name: '1班' });
  const sent = [];
  const router = { sendInstruction: async (ident, cmd) => { sent.push(cmd); return { ok: true, sent: 2, id: 'i1' }; } };
  const r = await store.upsertAutomation('tn_default', 'class-01', {
    id: rule.id || 'rule-1', cron_expression: rule.cron_expression || '',
    trigger_kind: rule.trigger_kind || 'cron', condition: rule.condition || {},
    action_type: rule.action_type || 'lock', payload: rule.payload || {}, enabled: true,
  });
  const engine = new AutomationEngine({ store, router, log: () => {} });
  engine.compile(r);
  return { engine, sent, store, r };
}

test('定时触发：命中分钟经 router 下发，且租户/班由规则钉死', async () => {
  const { engine, sent } = await engineWithRule({ cron_expression: '0 8 * * *' });
  const at = new Date(2026, 10, 5, 8, 0, 5);
  await engine.tick(at);
  assert.equal(sent.length, 1);
  assert.equal(sent[0].action, 'lock');
  assert.equal(sent[0].schoolId, 'tn_default');
  assert.equal(sent[0].classId, 'class-01');
  assert.equal(engine.statsSnapshot().cronFired, 1);
});

test('同一分钟不重复触发（lastRun 去重）', async () => {
  const { engine, sent } = await engineWithRule({ cron_expression: '* * * * *' });
  const at = new Date(2026, 10, 5, 8, 0, 5);
  await engine.tick(at);
  await engine.tick(at);
  assert.equal(sent.length, 1);
});

test('disabled 规则不触发（tick 从 store 读最新 enabled 状态）', async () => {
  const { engine, sent, r, store } = await engineWithRule({ cron_expression: '* * * * *' });
  await store.upsertAutomation('tn_default', 'class-01', { ...r, enabled: false });
  await engine.tick(new Date(2026, 10, 5, 8, 0, 5));
  assert.equal(sent.length, 0, '已禁用的规则绝不下发指令');
});

test('条件触发：连续 3 次 80dB 才下发（避免单次噪声误触发）', async () => {
  const { engine, sent } = await engineWithRule({
    trigger_kind: 'condition', action_type: 'screenshot',
    condition: { metric: 'noise_db', threshold: 80, consecutive: 3 },
  });
  const sample = (v) => ({ uid: 'd1', schoolId: 'tn_default', classId: 'class-01', type: 'noise_db', value: v });
  await engine.onSample(sample(81)); await engine.onSample(sample(82));
  assert.equal(sent.length, 0, '两次不够，不能触发');
  await engine.onSample(sample(85));
  assert.equal(sent.length, 1, '第三次达标才触发');
  assert.equal(sent[0].action, 'screenshot');
  // 中间插入一次低于阈值应清空连续计数
  await engine.onSample(sample(70)); await engine.onSample(sample(85)); await engine.onSample(sample(85));
  assert.equal(sent.length, 1, '计数已清零，仍不触发');
  await engine.onSample(sample(85));
  assert.equal(sent.length, 2);
});
