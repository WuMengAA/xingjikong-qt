// 协议层 v1 —— 与现役 Stelarith-cloud/src/protocol.js **逐字对齐**。
//
// 为什么新后端要照抄而不是另发明：裁决 wire_target = 「新后端自定 /ws/admin，
// 被控端保持现有协议不动，只由新后端兼容 /ws/agent」。现役被控端
// (Stelarith-control-qt/src/main.cpp:705) 发的是 v1 信封 register，云端回
// registered / registration-ok；改一个字节就是几百台设备连不上 —— 这是"造成瓶颈"
// 的头号风险。本文件是唯一兼容面，改动必须同步回归 tests/protocol.test.mjs。
//
// 三件事：① 入向把 v1 信封 + 旧扁平格式规范成同一种内部表示（双认，不破现役）；
//         ② 出向按对端能力发 v1 或扁平（对端发什么格式就回什么格式）；
//         ③ 错误统一错误码 + 人话原因，任何拒绝都不许静默（fail-silent 红线）。

export const PROTOCOL_VERSION = 1;

/** 错误码 → 是否关闭连接（true=关）。关闭码沿用既有约定，避免老客户端困惑。 */
export const ERR = {
  BAD_VERSION: { close: 4001, msg: '协议版本不支持' },
  BAD_JSON: { close: 4003, msg: '消息不是合法 JSON' },
  BAD_PAYLOAD: { close: 0, msg: '消息缺必填字段' },
  UNKNOWN_TYPE: { close: 0, msg: '消息类型不认识' },
  AUTH_REQUIRED: { close: 4003, msg: '握手（register/auth）之前不能发别的消息' },
  BAD_TOKEN: { close: 4004, msg: '令牌校验失败' },
  AUTH_FAILED: { close: 4006, msg: '管理端鉴权失败' },
  HANDSHAKE_TIMEOUT: { close: 4002, msg: '握手超时' },
  HEARTBEAT_TIMEOUT: { close: 4000, msg: '心跳超时，判定离线' },
  NOT_SUBSCRIBED: { close: 0, msg: '没有订阅这台设备' },
  DEVICE_OFFLINE: { close: 0, msg: '设备不在线' },
  FORBIDDEN: { close: 0, msg: '越权：目标不在你的作用域内' },
  REAUTH_REQUIRED: { close: 0, msg: '需要重新验证密码后才能执行该操作' },
};

/** 语义码 → 数字码（与现役 ECODES 同一套，模块 AU/DV/CM/PV/SY）。 */
export const ECODES = {
  AU1001: { sem: 'BAD_CREDENTIALS', msg: '账号或密码错误', http: 401 },
  AU1002: { sem: 'BAD_TOKEN', msg: '令牌校验失败', http: 401 },
  AU1003: { sem: 'REAUTH_REQUIRED', msg: '需要重新验证密码', http: 403 },
  DV1001: { sem: 'DEVICE_OFFLINE', msg: '设备不在线', http: 404 },
  CM1001: { sem: 'UNKNOWN_TYPE', msg: '消息类型不认识', http: 400 },
  PV1001: { sem: 'FORBIDDEN', msg: '越权访问', http: 403 },
  SY1001: { sem: 'BAD_JSON', msg: '消息不是合法 JSON', http: 400 },
};

/**
 * 规范化一条入向文本消息。
 * @returns {{ok:true,v:number,type:string,id:string,ts:number,payload:object,legacy:boolean}}
 *          | {{ok:false,code:string,detail:string}}
 */
export function parseIncoming(text) {
  let obj;
  try { obj = JSON.parse(text); }
  catch (e) { return { ok: false, code: 'BAD_JSON', detail: e.message }; }
  if (!obj || typeof obj !== 'object' || Array.isArray(obj))
    return { ok: false, code: 'BAD_PAYLOAD', detail: '不是对象' };

  // v1 信封：有 v + type + payload
  if (Object.prototype.hasOwnProperty.call(obj, 'v') && obj.payload !== undefined) {
    const v = Number(obj.v);
    if (!Number.isFinite(v)) return { ok: false, code: 'BAD_VERSION', detail: 'v 不是数字' };
    if (v !== PROTOCOL_VERSION)
      return { ok: false, code: 'BAD_VERSION', detail: `收到 v${v}，本服务端只支持 v${PROTOCOL_VERSION}` };
    if (typeof obj.type !== 'string' || !obj.type)
      return { ok: false, code: 'BAD_PAYLOAD', detail: '缺 type' };
    return {
      ok: true, v, type: obj.type,
      id: typeof obj.id === 'string' ? obj.id : '',
      ts: Number(obj.ts) || Date.now(),
      payload: (obj.payload && typeof obj.payload === 'object' && !Array.isArray(obj.payload))
        ? obj.payload : {},
      legacy: false,
    };
  }

  // 旧扁平格式：{type, ...其余字段}
  if (typeof obj.type !== 'string' || !obj.type)
    return { ok: false, code: 'BAD_PAYLOAD', detail: '缺 type' };
  const { type, id, ts, ...rest } = obj;
  return {
    ok: true, v: 0, type,
    id: id === undefined ? '' : String(id),
    ts: Number(ts) || Date.now(),
    payload: rest,
    legacy: true,
  };
}

/** 出向封装：对端是 v1 就发信封，是旧客户端就发旧扁平格式（保证过渡期不断链）。 */
export function wrapOutgoing(peerV1, type, payload = {}, id = '') {
  if (peerV1) return JSON.stringify({ v: PROTOCOL_VERSION, type, id, ts: Date.now(), payload });
  return JSON.stringify({ type, id, ts: Date.now(), ...payload });
}

/** 统一错误帧（永远带人话原因，绝不静默）。 */
export function errorFrame(peerV1, code, detail, extra = {}) {
  const e = ERR[code] || { close: 0, msg: code };
  const numeric = Object.keys(ECODES).find((k) => ECODES[k].sem === code) || '';
  return wrapOutgoing(peerV1, 'error', {
    code, ecode: numeric, message: detail || e.msg, close: e.close, ...extra,
  });
}

/** 字符串常量时间比较（防时序侧信道）。 */
export function safeEqual(a, b) {
  const aa = String(a ?? ''), bb = String(b ?? '');
  if (aa.length !== bb.length) return false;
  let diff = 0;
  for (let i = 0; i < aa.length; i++) diff |= aa.charCodeAt(i) ^ bb.charCodeAt(i);
  return diff === 0;
}
