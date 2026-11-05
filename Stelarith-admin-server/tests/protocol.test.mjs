// 协议层单测：兼容现役被控端 v1 信封 / 旧扁平 / 二进制帧零拷贝透传
import test from 'node:test';
import assert from 'node:assert/strict';
import {
  parseIncoming, wrapOutgoing, errorFrame, safeEqual, PROTOCOL_VERSION,
} from '../src/protocol/codec.js';
import { makeFrame, parseFrame, relayFrame } from '../src/protocol/frame.js';

test('v1 信封规范化（现役被控端 register 形状）', () => {
  const p = parseIncoming(JSON.stringify({
    v: 1, type: 'register', id: '', ts: 123,
    payload: { uid: 'class_xlzx_2028_08', token: 't', version: '0.6.69-alpha.1', caps: {}, channel: 'alpha' },
  }));
  assert.equal(p.ok, true);
  assert.equal(p.legacy, false);
  assert.equal(p.type, 'register');
  assert.equal(p.payload.uid, 'class_xlzx_2028_08');
  assert.equal(p.payload.version, '0.6.69-alpha.1');
});

test('旧扁平格式也认（过渡期不断链）', () => {
  const p = parseIncoming(JSON.stringify({ type: 'heartbeat', id: 7, ts: 1, seq: 3 }));
  assert.equal(p.ok, true);
  assert.equal(p.legacy, true);
  assert.equal(p.id, '7');
  assert.equal(p.payload.seq, 3);
});

test('坏 JSON / 坏版本 / 缺 type 都明确拒绝（fail-silent 红线）', () => {
  assert.equal(parseIncoming('{').code, 'BAD_JSON');
  assert.equal(parseIncoming(JSON.stringify({ v: 9, type: 'x', payload: {} })).code, 'BAD_VERSION');
  assert.equal(parseIncoming(JSON.stringify({ payload: {} })).code, 'BAD_PAYLOAD');
  assert.equal(parseIncoming('[]').code, 'BAD_PAYLOAD');
});

test('出向按对端能力回信封或扁平', () => {
  const v1 = JSON.parse(wrapOutgoing(true, 'registered', { heartbeatMs: 10000 }));
  assert.equal(v1.v, PROTOCOL_VERSION);
  assert.equal(v1.type, 'registered');
  assert.equal(v1.payload.heartbeatMs, 10000);
  const flat = JSON.parse(wrapOutgoing(false, 'registration-ok', { heartbeatMs: 10000 }));
  assert.equal(flat.v, undefined);
  assert.equal(flat.heartbeatMs, 10000);
});

test('错误帧带人话原因 + 关闭码 + ecode', () => {
  const e = JSON.parse(errorFrame(true, 'BAD_TOKEN', '令牌不对'));
  assert.equal(e.type, 'error');
  assert.equal(e.payload.code, 'BAD_TOKEN');
  assert.equal(e.payload.message, '令牌不对');
  assert.equal(e.payload.close, 4004);
});

test('safeEqual 常量时间比较', () => {
  assert.equal(safeEqual('abc', 'abc'), true);
  assert.equal(safeEqual('abc', 'abd'), false);
  assert.equal(safeEqual('abc', 'ab'), false);
});

test('二进制帧：v1 带头帧解析 + payload 零拷贝透传（同一个 Buffer 引用）', () => {
  const jpeg = Buffer.from([0xff, 0xd8, 0xff, 0xe0, 0x00, 0x10, 0x4a, 0x46]);
  const raw = makeFrame('dev-1', 42, 'image/jpeg', jpeg);
  const p = parseFrame(raw);
  assert.equal(p.ok, true);
  assert.equal(p.framed, true);
  assert.equal(p.uid, 'dev-1');
  assert.equal(p.seq, 42);
  assert.equal(p.bytes, jpeg.length);
  // ★ 核心：透传返回的是**同一个 Buffer**，一个字节都没重新编码
  assert.equal(relayFrame(p, 'dev-1'), raw);
  assert.equal(p.payload.toString('hex'), jpeg.toString('hex'));
});

test('二进制帧：未来 mime=video/h264 同样不解析（路由层零改动）', () => {
  const h264 = Buffer.from([0x00, 0x00, 0x00, 0x01, 0x67, 0x42, 0xc0, 0x1e]);
  const raw = makeFrame('dev-2', 7, 'video/h264', h264);
  const p = parseFrame(raw);
  assert.equal(p.mime, 'video/h264');
  assert.equal(relayFrame(p, 'dev-2'), raw);
});

test('旧裸 JPEG 帧：补 v1 头后 payload 仍零拷贝', () => {
  const jpeg = Buffer.from([0xff, 0xd8, 0xff, 0xd9]);
  const p = parseFrame(jpeg);
  assert.equal(p.ok, true);
  assert.equal(p.framed, false);
  const out = relayFrame(p, 'dev-legacy');
  assert.equal(out === jpeg, false);          // 补了头
  const q = parseFrame(out);
  assert.equal(q.uid, 'dev-legacy');
  assert.equal(q.payload.toString('hex'), jpeg.toString('hex'));
});

test('首字节为 1 但头不完整 → 按现役判据回落成旧裸帧（不是崩溃）', () => {
  // 现役 protocol.js 的判据：首字节 1 且 headerLen 合理才认 v1 带头帧，
  // 否则当旧客户端的裸 JPEG —— 老设备的 JPEG 首字节恰好可能不是 FF，必须容错。
  const short = Buffer.alloc(3);
  short.writeUInt8(1, 0); short.writeUInt16BE(10, 1);   // 声明 10 字节头但后面没数据
  const p = parseFrame(short);
  assert.equal(p.ok, true);
  assert.equal(p.framed, false);                         // 回落裸帧
  const q = parseFrame(relayFrame(p, 'dev-legacy'));
  assert.equal(q.uid, 'dev-legacy');                     // 补头后能路由
  // 真正会被拒的坏帧：头长度合法但 JSON 解析不了 ⇒ 明确 ok:false，不静默透传
  const badJson = Buffer.from('{oops');
  const head = Buffer.alloc(3);
  head.writeUInt8(1, 0); head.writeUInt16BE(badJson.length, 1);
  const bad = parseFrame(Buffer.concat([head, badJson]));
  assert.equal(bad.ok, false);
  assert.match(bad.reason, /帧头 JSON 坏/);
});
