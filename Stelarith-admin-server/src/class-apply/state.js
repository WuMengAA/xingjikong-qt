// 班级创建申请 · 状态机（纯函数，零 IO）
//
// 状态只有四个：pending / approved / rejected / bound。中间没有"大概批了"。
// 合法迁移一张表，别处不许再写一遍 if (status === ...)：
//   pending   --approve--> approved   （顺带幂等建班）
//   pending   --reject-->  rejected   （必须给理由）
//   approved  --bind-->    bound      （设备 uid 全部校验过后才写）
//   approved  --reject-->  rejected   （建了班也能驳回，班要随之停用，由服务层处理）
// 其余一律 CONFLICT（409 语义：与资源当前状态冲突，见 RFC 7231 §6.5.8），
// 不是 400，也不是静默 no-op —— 静默会让"点了没反应"变成最难查的一类。

export const STATES = Object.freeze(['pending', 'approved', 'rejected', 'bound']);

const ALLOWED = Object.freeze({
  approve: { from: ['pending'],           to: 'approved' },
  // 只许 pending 驳回：approved 之后驳回会留下「班已建、申请已驳」的孤儿班，
  // 本版没有班级软删接口，故宁可不给这条迁移，也不制造静默的脏数据。
  reject:  { from: ['pending'],           to: 'rejected' },
  bind:    { from: ['approved'],          to: 'bound' },
});

/** 判一次迁移。返回 { ok, code, message, to }；ok=false 时 code 直接映射 HTTP 状态。 */
export function transition(status, action) {
  const cur = String(status || '');
  if (!STATES.includes(cur))
    return { ok: false, code: 'UNKNOWN_STATE', message: `未知状态：${cur}`, to: cur };
  const rule = ALLOWED[action];
  if (!rule)
    return { ok: false, code: 'UNKNOWN_ACTION', message: `未知操作：${action}`, to: cur };
  if (!rule.from.includes(cur))
    return { ok: false, code: 'CONFLICT', message: `当前状态 ${cur} 不允许 ${action}（只允许 ${rule.from.join('/')}）`, to: cur };
  return { ok: true, code: 'OK', message: '', to: rule.to };
}

/** 驳回理由：必填且不能只有空白。理由为空时驳回本身不成立（409 之外的 422 语义）。 */
export function validateReject(reason) {
  const s = (reason === undefined || reason === null) ? '' : String(reason).trim();
  if (!s) return { ok: false, code: 'REASON_REQUIRED', message: '驳回必须写理由（1..200 字符）' };
  if (s.length > 200) return { ok: false, code: 'REASON_RANGE', message: '驳回理由不超过 200 字符' };
  return { ok: true, code: 'OK', value: s };
}

/** 列表筛选：status 为空/非法时不过滤（不悄悄把 pending 当成默认）。 */
export function filterByStatus(rows, status) {
  const s = String(status || '').trim();
  if (!s) return rows.slice();
  if (!STATES.includes(s)) return rows.slice();
  return rows.filter((r) => r.status === s);
}

/** 一页结论：给前端一句话，不用它自己数。无申请时说「还没有」，不写「0 个班」。 */
export function verdict(rows) {
  if (!Array.isArray(rows) || rows.length === 0)
    return '还没有班级创建申请';
  const n = (s) => rows.filter((r) => r.status === s).length;
  const p = n('pending'), a = n('approved'), b = n('bound'), rj = n('rejected');
  const parts = [];
  if (p) parts.push(`${p} 条待审批`);
  if (a) parts.push(`${a} 条已建班待绑定`);
  if (b) parts.push(`${b} 条已绑定`);
  if (rj) parts.push(`${rj} 条已驳回`);
  return parts.join(' · ');
}
