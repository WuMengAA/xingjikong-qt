// 班级创建申请 · 数据录入字段字典（纯函数，零 IO，可直接单测）
//
// 「行业标准进行数据录入」在本项目里不编造条文号，只认三条**能 grep 到的一手依据**：
//   ① AGENTS.md §4 命名规范：被控端 `class_<校简称>_<届>_<班号>`（例 class_xlzx_2028_08），
//      管理端 `admin_...`，每台唯一、全小写、稳定可 grep。本模块的 classIdOf() 逐字照抄。
//   ② RFC 7231 §6.5.8「409 Conflict」：请求与**目标资源当前状态**冲突时返回 409。
//      同租户同班号已存在 = 冲突，不是格式错，也不是 500。审批准入按它建状态机。
//   ③ RFC 7231 §4.3.3「POST 不幂等」：重复提交会建出两个资源。用 clientRequestId
//      业务幂等键补上幂等性，同键返回原申请而不是"又建一个"。
//   JY/T 1001《教育管理信息·教育管理基础代码》作为对标方向登记，原文本次未取到，
//   不引具体条文号、不冒充已核对（见 docs/班级申请-数据录入规范.md）。
//
// 三条录入纪律：
//   · 不猜：判不出的字段（校简称不在白名单格式里）直接报 FORMAT，不给"建议名"。
//   · 不漂移：年级由「届 + 学段 + 当前学年」算出，不让人手填（手填的年级会和届对不上）。
//   · 不静默：任何字段不合规都进 errors 数组，带 field/code/message 三元组，前端可逐格提示。

export const STAGES = Object.freeze({
  primary: { label: '小学', grades: 6 },
  junior:  { label: '初中', grades: 3 },
  senior:  { label: '高中', grades: 3 },
  mixed:   { label: '完中', grades: 6 },
});

/** 字段字典：前端据此渲染表单（label / placeholder / 规则 / 是否必填），不另写一份说明。 */
export const FIELD_SPEC = Object.freeze([
  { field: 'schoolShort', label: '校简称', required: true,  rule: '[a-z0-9]{2,12} 小写', example: 'xlzx',
    hint: '学校简称，全小写字母/数字；一旦签发不再改（改了所有班级码当场变孤儿）。' },
  { field: 'enrollYear',  label: '入学届', required: true,  rule: '19xx / 20xx 四位年份', example: '2028',
    hint: '按入学年份写「届」，不按毕业年份——同一届只允许一种写法（ISO 8601 年份表示）。' },
  { field: 'classNo',     label: '班号',   required: true,  rule: '两位数字，零填充', example: '08',
    hint: '同届内班号唯一；08 与 8 视为不同写法时以零填充为准。' },
  { field: 'stage',       label: '学段',   required: true,  rule: 'primary|junior|senior|mixed', example: 'senior',
    hint: '用来算当前年级，不直接存年级数。' },
  { field: 'className',   label: '班名',   required: true,  rule: '1..24 字符', example: '高二 8 班',
    hint: '展示名，允许中文/数字/字母/空格/连字符/括号；仅空白不算名字。' },
  { field: 'applicant',   label: '申请人', required: true,  rule: '1..32 字符', example: '吴老师',
    hint: '谁提交的，审批流水要用。' },
  { field: 'reason',      label: '申请理由', required: false, rule: '0..200 字符', example: '新装 8 台设备',
    hint: '选填；但「驳回」时必须给理由，不给不让驳回。' },
  { field: 'contact',     label: '联系方式', required: false, rule: '0..64 字符', example: '',
    hint: '选填；不做格式校验（电话/邮箱/工号都允许）。' },
  { field: 'clientRequestId', label: '幂等键', required: false, rule: '[A-Za-z0-9._:-]{8,64}', example: 'req-2026-0001',
    hint: '同键重复提交返回原申请，不新建（RFC 7231 §4.3.3 POST 非幂等的业务补偿）。' },
]);

const RE_SHORT = /^[a-z0-9]{2,12}$/;
const RE_YEAR  = /^(?:19|20)\d{2}$/;
const RE_NO    = /^\d{2}$/;
const RE_IDEMP = /^[A-Za-z0-9._:-]{8,64}$/;
const RE_NAME  = /^[\u4e00-\u9fa5A-Za-z0-9()（）\- ]{1,24}$/;

/** canonical 班级码：与 AGENTS §4 完全一致，不另造第二套。 */
export function classIdOf(v) {
  const s = String((v && v.schoolShort) || '').trim();
  const y = String((v && v.enrollYear) || '').trim();
  const n = String((v && v.classNo) || '').trim();
  if (!RE_SHORT.test(s) || !RE_YEAR.test(y) || !RE_NO.test(n)) return '';
  return `class_${s}_${y}_${n}`;
}

/** 管理端码（只展示、不入库），同AGENTS §4。 */
export function adminIdOf(v) {
  const id = classIdOf(v);
  return id ? 'admin_' + id.slice('class_'.length) : '';
}

/**
 * 当前年级：由届 + 学段 + 当前学年算出，不手填。
 * 学年按 9 月 1 日切换；算不出（未来届 / 已毕业 / 学段未知）返回 0 = 没有读数，
 * 不返回 0 年级假装"一年级"（ftop：硬件不给的读数显示 unavailable，不显示 0）。
 */
export function gradeOf(stage, enrollYear, now = new Date()) {
  const y = Number(enrollYear);
  const st = STAGES[stage];
  if (!st || !Number.isInteger(y) || !RE_YEAR.test(String(enrollYear))) return 0;
  const yr = now.getFullYear();
  const academicStart = new Date(yr, 8, 1);            // 本月 9/1
  const academicYear = now >= academicStart ? yr : yr - 1;
  const g = academicYear - y + 1;
  return (g >= 1 && g <= st.grades) ? g : 0;            // 未入学/已毕业 = 0
}

function err(field, code, message) { return { field, code, message }; }
const trim = (x) => (x === undefined || x === null) ? '' : String(x).trim();

/** 校验一份创建申请。返回 { ok, errors, value }；value 是归一化后的字段（不含派生 id）。 */
export function validateSubmission(raw) {
  const r = (raw && typeof raw === 'object') ? raw : {};
  const errors = [];
  const v = {
    schoolShort: trim(r.schoolShort),
    enrollYear:  trim(r.enrollYear),
    classNo:     trim(r.classNo),
    stage:       trim(r.stage),
    className:   trim(r.className),
    applicant:   trim(r.applicant),
    reason:      trim(r.reason),
    contact:     trim(r.contact),
    clientRequestId: trim(r.clientRequestId),
  };
  if (!v.schoolShort) errors.push(err('schoolShort', 'REQUIRED', '校简称不能为空'));
  else if (!RE_SHORT.test(v.schoolShort)) errors.push(err('schoolShort', 'FORMAT', '校简称须为 2..12 位小写字母或数字'));
  if (!v.enrollYear) errors.push(err('enrollYear', 'REQUIRED', '入学届不能为空'));
  else if (!RE_YEAR.test(v.enrollYear)) errors.push(err('enrollYear', 'FORMAT', '入学届须为 19xx/20xx 四位年份'));
  if (!v.classNo) errors.push(err('classNo', 'REQUIRED', '班号不能为空'));
  else if (!RE_NO.test(v.classNo)) errors.push(err('classNo', 'FORMAT', '班号须为两位数字（08 不是 8）'));
  if (!v.stage) errors.push(err('stage', 'REQUIRED', '学段不能为空'));
  else if (!STAGES[v.stage]) errors.push(err('stage', 'ENUM', '学段须为 primary/junior/senior/mixed'));
  if (!v.className) errors.push(err('className', 'REQUIRED', '班名不能为空'));
  else if (!RE_NAME.test(v.className)) errors.push(err('className', 'FORMAT', '班名 1..24 字符，仅中文/数字/字母/空格/连字符/括号'));
  if (!v.applicant) errors.push(err('applicant', 'REQUIRED', '申请人不能为空'));
  else if (v.applicant.length > 32) errors.push(err('applicant', 'RANGE', '申请人不超过 32 字符'));
  if (v.reason.length > 200) errors.push(err('reason', 'RANGE', '申请理由不超过 200 字符'));
  if (v.contact.length > 64) errors.push(err('contact', 'RANGE', '联系方式不超过 64 字符'));
  if (v.clientRequestId && !RE_IDEMP.test(v.clientRequestId))
    errors.push(err('clientRequestId', 'FORMAT', '幂等键须为 8..64 位 [A-Za-z0-9._:-]'));
  if (errors.length === 0 && !classIdOf(v))
    errors.push(err('classId', 'FORMAT', '由校简称/届/班号拼不出合法班级码'));
  return { ok: errors.length === 0, errors, value: v };
}

/** 校验绑定请求：设备 uid 列表；空列表 = 只建班不绑设备（合法）。 */
export function validateBind(raw) {
  const r = (raw && typeof raw === 'object') ? raw : {};
  const errors = [];
  const list = Array.isArray(r.deviceUids) ? r.deviceUids : [];
  const uids = [];
  for (const u of list) {
    const s = trim(u);
    if (!s) { errors.push(err('deviceUids', 'FORMAT', '设备 uid 不能是空串')); continue; }
    if (s.length > 128) { errors.push(err('deviceUids', 'RANGE', '设备 uid 不超过 128 字符')); continue; }
    if (!uids.includes(s)) uids.push(s);           // 去重，不重复绑
  }
  if (!Array.isArray(r.deviceUids) && r.deviceUids !== undefined)
    errors.push(err('deviceUids', 'FORMAT', 'deviceUids 须为数组'));
  return { ok: errors.length === 0, errors, value: { deviceUids: uids } };
}

/** 前端表单说明：把字典直接吐出去，避免前端再抄一份 placeholder。 */
export function fieldGuide() {
  return FIELD_SPEC.map((f) => ({
    field: f.field, label: f.label, required: f.required,
    rule: f.rule, example: f.example, hint: f.hint,
  }));
}
