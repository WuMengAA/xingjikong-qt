// 班级创建申请 · 服务层（编排，唯一真源）。业务判断只在这里，路由是薄壳。
//
// 三个外部约束逐字落地：
//   · RFC 7231 §6.5.8「409 Conflict」：与资源当前状态冲突 → 409，且回包要带足够信息让人能改了重提。
//   · RFC 7231 §4.3.3「POST 非幂等」：重复提交会建出两个资源 → clientRequestId 业务幂等键。
//   · ftop README「unavailable, never zero」：算不出的年级返回 0 并在文案里说清，不装成一年级。
//
// 租户铁律（AGENTS / routes.js 头注释）：schoolId 只能来自 req.identity，服务层不接裸 tenant 参数。
// 班级码唯一真源：fields.classIdOf()（与 AGENTS §4 命名规范逐字一致）。

import { randomUUID } from 'node:crypto';
import { validateSubmission, validateBind, classIdOf, adminIdOf, gradeOf, fieldGuide, STAGES } from './fields.js';
import { transition, validateReject, filterByStatus, verdict, STATES } from './state.js';

const APPLY_PREFIX = 'ca_';
const nowIso = () => new Date().toISOString();
function fail(code, message, extra = {}) { return { ok: false, code, message, ...extra }; }
function done(data, message = '') { return { ok: true, code: 'OK', message, data }; }

export class ClassApplyService {
  constructor(store) {
    if (!store) throw new Error('ClassApplyService 需要 store');
    this.store = store;
  }

  /** 前端录入依据：字段字典 + 学段表，前端不再自己抄一份 placeholder。 */
  fields() {
    return { ok: true, code: 'OK', data: { fields: fieldGuide(), stages: STAGES, states: STATES } };
  }

  /** 提交创建申请。返回 {ok,code,message,data|errors}。 */
  async submit(schoolId, raw, actor = '') {
    const s = validateSubmission(raw);
    if (!s.ok) return fail('INVALID_FIELDS', '录入字段不合规', { errors: s.errors });
    const v = s.value;
    const classId = classIdOf(v);
    // 幂等：同键返回原申请，不新建（POST 非幂等的业务补偿）。
    if (v.clientRequestId) {
      const prev = await this.store.getClassApplyByIdem(schoolId, v.clientRequestId);
      if (prev) return done(prev, '同一幂等键已有申请，返回原申请（未新建）');
    }
    // 409：目标资源当前状态冲突。回包带 classId / existing，让人能改了重提。
    const existingClass = await this.store.getClass(schoolId, classId);
    if (existingClass) return fail('CONFLICT', '班级码 ' + classId + ' 已存在（已创建的班请走「已创建绑定」）', { classId });
    const same = await this.store.getClassApplyByClassId(schoolId, classId);
    const active = (same || []).find((x) => x.status === 'pending' || x.status === 'approved' || x.status === 'bound');
    if (active) return fail('CONFLICT', '班级码 ' + classId + ' 已有在途申请 ' + active.id + '（' + active.status + '）', { classId, existing: active.id });
    const ts = nowIso();
    const row = {
      id: APPLY_PREFIX + randomUUID(), school_id: schoolId, class_id: classId,
      status: 'pending', fields: { ...v }, stage_label: STAGES[v.stage].label,
      grade: gradeOf(v.stage, v.enrollYear, new Date(ts)), admin_id: adminIdOf(v),
      applicant: v.applicant, reason: v.reason, contact: v.contact,
      client_request_id: v.clientRequestId || null, created_by: actor,
      created_at: ts, updated_at: ts, review_note: '', reviewed_by: '', reviewed_at: null,
      bound_devices: [],
    };
    // created 只给路由判 201/200：幂等命中返回原申请不能报 201 Created（没新建资源）。
    const saved = await this.store.upsertClassApply(schoolId, classId, row);
    return { ...done(saved, '申请已提交，等待审批'), created: true };
  }

  async list(schoolId, status) {
    const all = await this.store.listClassApplies(schoolId);
    const rows = filterByStatus(all, status);
    return done({ rows, total: all.length, verdict: verdict(all) });
  }

  async get(schoolId, id) {
    const row = await this.store.getClassApply(schoolId, String(id || ''));
    return row ? done(row) : fail('NOT_FOUND', '申请 ' + id + ' 不存在');
  }

  /** 审批通过：幂等建班。班已存在时不重复建，也不算失败。 */
  async approve(schoolId, id, actor = '') {
    const row = await this.store.getClassApply(schoolId, String(id || ''));
    if (!row) return fail('NOT_FOUND', '申请 ' + id + ' 不存在');
    const t = transition(row.status, 'approve');
    if (!t.ok) return fail(t.code, t.message, { status: row.status });
    const existing = await this.store.getClass(schoolId, row.class_id);
    const created = !existing;
    if (!existing) await this.store.upsertClass(schoolId, {
      id: schoolId + ':' + row.class_id, class_id: row.class_id, name: row.fields.className,
    });
    const ts = nowIso();
    const saved = await this.store.upsertClassApply(schoolId, row.class_id, {
      ...row, status: t.to, reviewed_by: actor, reviewed_at: ts, updated_at: ts,
    });
    return done({ ...saved, class_created: created },
      created ? '已批准，班级已创建' : '已批准，班级此前已存在（未重复创建）');
  }

  /** 驳回：必须给理由。approved 之后不许驳回（不留孤儿班，见 state.js）。 */
  async reject(schoolId, id, raw, actor = '') {
    const row = await this.store.getClassApply(schoolId, String(id || ''));
    if (!row) return fail('NOT_FOUND', '申请 ' + id + ' 不存在');
    const t = transition(row.status, 'reject');
    if (!t.ok) return fail(t.code, t.message, { status: row.status });
    const r = validateReject(raw && raw.reason);
    if (!r.ok) return fail(r.code, r.message);
    const ts = nowIso();
    const saved = await this.store.upsertClassApply(schoolId, row.class_id, {
      ...row, status: t.to, review_note: r.value, reviewed_by: actor,
      reviewed_at: ts, updated_at: ts,
    });
    return done(saved, '已驳回：' + r.value);
  }

  /** 申请内绑定：只对 approved 的申请生效，逐台记录是新建还是改绑。 */
  async bind(schoolId, id, raw, actor = '') {
    const row = await this.store.getClassApply(schoolId, String(id || ''));
    if (!row) return fail('NOT_FOUND', '申请 ' + id + ' 不存在');
    const t = transition(row.status, 'bind');
    if (!t.ok) return fail(t.code, t.message, { status: row.status });
    const b = validateBind(raw);
    if (!b.ok) return fail('INVALID_FIELDS', '设备 uid 不合规', { errors: b.errors });
    const r = await this.#bindDevices(schoolId, row.class_id, b.value.deviceUids);
    const saved = await this.store.upsertClassApply(schoolId, row.class_id, {
      ...row, status: t.to, bound_devices: r.devices.map((x) => x.uid), updated_at: nowIso(),
    });
    return done({ ...saved, devices: r.devices }, r.message);
  }

  /** 已创建绑定：把设备绑到**一张已经存在的班级表**，不走申请流程。 */
  async bindExisting(schoolId, classIdRaw, raw, actor = '') {
    const classId = String(classIdRaw || '').trim();
    if (!classId) return fail('REQUIRED', '班号不能为空', { errors: [{ field: 'classId', code: 'REQUIRED', message: '班号不能为空' }] });
    const c = await this.store.getClass(schoolId, classId);
    if (!c) return fail('NOT_FOUND', '班级 ' + classId + ' 不存在（还没创建或还没批准）', { classId });
    const b = validateBind(raw);
    if (!b.ok) return fail('INVALID_FIELDS', '设备 uid 不合规', { errors: b.errors });
    const r = await this.#bindDevices(schoolId, classId, b.value.deviceUids);
    return done({ classId, className: c.name, devices: r.devices }, r.message);
  }

  /** 已创建班级清单（绑定页的下拉真源），顺带给出每班已绑台数。 */
  async createdClasses(schoolId) {
    const classes = await this.store.listClasses(schoolId);
    const devs = await this.store.listDevices(schoolId, null);
    const rows = classes.map((c) => ({
      class_id: c.class_id, name: c.name,
      bound: devs.filter((d) => d.class_id === c.class_id).length,
    }));
    return done({ rows, total: rows.length }, rows.length ? '' : '还没有已创建的班级');
  }

  async #bindDevices(schoolId, classId, uids) {
    const devices = [];
    for (const uid of uids) {
      const r = await this.store.bindDeviceToClass(schoolId, classId, uid);
      devices.push({ uid, created: !!r.created });
    }
    const made = devices.filter((x) => x.created).length;
    const moved = devices.length - made;
    const parts = [];
    if (moved) parts.push(moved + ' 台改绑');
    if (made) parts.push(made + ' 台新登记（尚未注册，状态离线）');
    return { devices, message: devices.length ? ('已绑定 ' + devices.length + ' 台到 ' + classId + '（' + parts.join(' · ') + '）') : '没有指定设备，班级保留为未绑定' };
  }
}

/** code → HTTP 状态。409/422/404/403 分开，不许一律 500，也不许一律 200 假装成功。 */
export function httpStatusOf(code) {
  if (code === 'OK') return 200;
  if (code === 'NOT_FOUND') return 404;
  if (code === 'FORBIDDEN') return 403;
  if (code === 'CONFLICT' || code === 'UNKNOWN_STATE') return 409;
  if (code === 'INVALID_FIELDS' || code === 'REQUIRED' || code === 'FORMAT' || code === 'RANGE' ||
      code === 'ENUM' || code === 'REASON_REQUIRED' || code === 'REASON_RANGE' || code === 'UNKNOWN_ACTION') return 422;
  return 500;
}

export { STATES, STAGES };