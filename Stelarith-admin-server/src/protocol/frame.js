// 二进制帧（与现役 Stelarith-cloud/src/protocol.js:152-205 对齐）。
//
// 用户方案要求「H264 二进制帧不解析直接透传」。这里如实说明一个**事实差异**：
//   现役被控端上行的二进制是 v1 frame 头 + JPEG 载荷（mime=image/jpeg），
//   不是 H264；真正的 H264 走 /ws/tunnel（RFB over WS）与 TCP 闪传中继，不经过 JSON 信令 WS。
// 所以本模块的做法是「**只解析 3 字节头 + JSON header 用来路由，payload 一律不碰、不拷贝语义**」：
//   既兼容现役 JPEG，也天然支持未来把 mime 换成 video/h264 —— 路由层不需要改一行。
// 判据沿用现役：「首字节为 1 且 headerLen 合理」= v1 带头帧，否则当裸 JPEG（旧客户端）。

import { PROTOCOL_VERSION } from './codec.js';

const HEAD_LEN = 3;   // [1B version][2B BE headerLen]

/** 造一帧（下行给管理端时用；上行解析见 parseFrame）。 */
export function makeFrame(uid, seq, mime, buf) {
  const header = Buffer.from(JSON.stringify({
    v: PROTOCOL_VERSION, type: 'frame', uid: String(uid), seq: Number(seq) || 0,
    ts: Date.now(), mime: String(mime || 'image/jpeg'), bytes: buf.length,
  }), 'utf8');
  const head = Buffer.alloc(HEAD_LEN);
  head.writeUInt8(PROTOCOL_VERSION, 0);
  head.writeUInt16BE(header.length, 1);
  return Buffer.concat([head, header, buf]);
}

/**
 * 解析入向二进制帧 —— **只解头，不解 payload**。
 * @returns {{ok:true, framed:boolean, header:object|null, payload:Buffer, uid:string, seq:number, mime:string}}
 *          | {{ok:false, reason:string}}
 */
export function parseFrame(data) {
  const buf = Buffer.isBuffer(data) ? data : Buffer.from(data);
  if (buf.length < HEAD_LEN) return { ok: false, reason: '帧太短' };

  const version = buf.readUInt8(0);
  const headerLen = buf.readUInt16BE(1);
  const framed = version === PROTOCOL_VERSION
    && headerLen > 0
    && headerLen <= 64 * 1024
    && HEAD_LEN + headerLen <= buf.length;

  if (!framed) {
    // 旧裸 JPEG：没有 uid，路由靠连接上注册时绑定的 uid（由 gateway 传入）。
    return {
      ok: true, framed: false, header: null, raw: buf, payload: buf,
      uid: '', seq: 0, mime: 'image/jpeg', bytes: buf.length,
    };
  }

  let header;
  try { header = JSON.parse(buf.subarray(HEAD_LEN, HEAD_LEN + headerLen).toString('utf8')); }
  catch (e) { return { ok: false, reason: `帧头 JSON 坏：${e.message}` }; }

  const payload = buf.subarray(HEAD_LEN + headerLen);   // ⚠️ 零拷贝视图，绝不 toString / JSON.parse
  return {
    ok: true, framed: true, header, raw: buf, payload,
    uid: typeof header.uid === 'string' ? header.uid : '',
    seq: Number(header.seq) || 0,
    mime: typeof header.mime === 'string' ? header.mime : 'image/jpeg',
    bytes: payload.length,
  };
}

/**
 * 透传封装：把收到的帧**原样**交给下游（不重新编码、不读 payload 内容）。
 * · 上游已是 v1 帧 → 直接返回同一个 Buffer 引用，一个字节都不动（零拷贝透传）。
 * · 上游是旧裸帧 → 补一个 v1 头，让新管理端也拿得到 uid/mime；payload 仍零拷贝。
 * @param {{raw:Buffer}} parsed  parseFrame 返回值（含 raw 原始 Buffer）
 * @param {string} fallbackUid   裸帧时用的 uid（来自该连接注册时绑定的 uid）
 */
export function relayFrame(parsed, fallbackUid = '') {
  if (parsed.framed) return parsed.raw;   // ★ 不解析、不重组、零拷贝
  return makeFrame(fallbackUid || parsed.uid, parsed.seq, parsed.mime, parsed.payload);
}
