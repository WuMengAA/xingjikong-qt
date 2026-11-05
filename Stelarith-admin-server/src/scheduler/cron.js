// 零依赖 cron 表达式解析（用户方案模块④「node-cron 或 bullmq」）
//
// 裁决 stack_strictness=骨架留接口：node-cron 本身零依赖可以实装，
// bullmq 依赖 Redis 服务 → 只留适配器接口（scheduler/bullmq-adapter.js）。
// 本文件实现标准 5 段 Vixie cron：分 时 日 月 周；支持 * / , - 与步进。
// 用「逐分钟比对」而非 setTimeout 递归链 —— 后者在系统休眠/时间跳变后会永久错位。

/** 解析单段为取值集合。 */
function parseField(expr, min, max) {
  const set = new Set();
  for (const part of String(expr).split(',')) {
    const [base, stepRaw] = part.split('/');
    const step = stepRaw ? Number(stepRaw) : 1;
    if (!Number.isFinite(step) || step <= 0) throw new Error(`cron 步进非法：${part}`);
    let lo = min, hi = max;
    if (base === '*' || base === '') { lo = min; hi = max; }
    else if (base.includes('-')) {
      [lo, hi] = base.split('-').map(Number);
      if (!Number.isFinite(lo) || !Number.isFinite(hi)) throw new Error(`cron 区间非法：${part}`);
    } else {
      lo = hi = Number(base);
      if (!Number.isFinite(lo)) throw new Error(`cron 值非法：${part}`);
    }
    if (lo < min || hi > max || lo > hi) throw new Error(`cron 越界：${part} (${min}-${max})`);
    for (let v = lo; v <= hi; v += step) set.add(v);
  }
  return set;
}

/** 编译 5 段表达式；返回 {matches(date)->bool}。 */
export function compileCron(expr) {
  const parts = String(expr || '').trim().split(/\s+/);
  if (parts.length !== 5) throw new Error('cron 必须是 5 段（分 时 日 月 周）');
  const minute = parseField(parts[0], 0, 59);
  const hour = parseField(parts[1], 0, 23);
  const dom = parseField(parts[2], 1, 31);
  const month = parseField(parts[3], 1, 12);
  const dow = parseField(parts[4], 0, 7);   // 0 与 7 都算周日
  const domWild = parts[2] === '*';
  const dowWild = parts[4] === '*';
  return {
    expr,
    matches(d = new Date()) {
      if (!minute.has(d.getMinutes()) || !hour.has(d.getHours()) || !month.has(d.getMonth() + 1)) return false;
      const dayOk = dom.has(d.getDate());
      const dowOk = dow.has(d.getDay()) || (d.getDay() === 0 && dow.has(7));
      // Vixie 语义：日/周都限定时取「或」（与 dsh 的 schedule_create 一致）
      if (!domWild && !dowWild) return dayOk || dowOk;
      if (!domWild) return dayOk;
      if (!dowWild) return dowOk;
      return true;
    },
  };
}

/** 判断两条规则是否在同一分钟内都应触发（供引擎去重）。 */
export function minuteKey(d = new Date()) {
  return `${d.getFullYear()}-${d.getMonth() + 1}-${d.getDate()}T${d.getHours()}:${d.getMinutes()}`;
}
