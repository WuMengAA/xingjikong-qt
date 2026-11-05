// BullMQ 适配器（用户方案模块④「node-cron 或 bullmq（基于 Redis 的任务队列）」）
//
// 裁决 stack_strictness=骨架留接口：bullmq 需要 Redis **服务**，本机未装 →
// 这里只定义接口与装配点，不 require('bullmq')（没装也能启动）。
// 配了 ADMIN_REDIS_URL 且装了 bullmq 时，可由 server.js 把 queue 注入
// AutomationEngine.enqueue()，把"到点触发"从本地 setInterval 换成分布式任务队列。
//
// ⚠️ 这是**接口**不是空实现：所有方法都明确抛"未启用"，绝不静默假装成功
//    （fail-silent 红线）。真正的实现切换点只有下面 createBullAdapter 一处。

export class BullMQAdapter {
  constructor({ queueName = 'stelarith-automations', redisUrl = '' } = {}) {
    this.queueName = queueName;
    this.redisUrl = redisUrl;
    this.queue = null;
  }
  /** 未启用时明确拒绝，不静默。 */
  get enabled() { return !!this.queue; }
  async add(job) {
    if (!this.enabled) throw new Error('BullMQ 未启用：需要 ADMIN_REDIS_URL + 安装 bullmq');
    return this.queue.add('automation', job, { removeOnComplete: 100, removeOnFail: 100 });
  }
  /** 由装配层在确认 Redis + bullmq 可用后调用。 */
  async attach(QueueCtor, connection) {
    this.queue = new QueueCtor(this.queueName, { connection });
    return this.queue;
  }
}

/** 装配点：返回 null 表示"留接口、暂不启用"（默认）。 */
export async function createBullAdapter({ redisUrl, log = () => {} } = {}) {
  if (!redisUrl) { log('[scheduler] BullMQ 留接口未启用（无 ADMIN_REDIS_URL）'); return null; }
  try {
    const { Queue } = await import('bullmq');
    const a = new BullMQAdapter({ redisUrl });
    await a.attach(Queue, { url: redisUrl });
    log('[scheduler] BullMQ 已启用（Redis 队列）');
    return a;
  } catch (e) {
    log(`[scheduler] BullMQ 未启用（${e.message}），使用内置 cron 引擎`);
    return null;
  }
}
