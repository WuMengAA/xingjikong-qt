// ConnectionGateway 组装（用户方案模块①）
// 把「握手鉴权 + 注册表 + 心跳」三件事接到 ws 的 upgrade / message / close 上。
// server.js 只调 gateway.attach(server)，不自己碰 ws 细节。

import { WebSocketServer } from 'ws';
import { CONFIG } from '../config.js';
import { ConnectionRegistry } from './registry.js';
import { RateLimiter, handleAgentHandshake, handleAdminHandshake, snd, sndErr } from './auth.js';
import { HeartbeatMonitor } from './heartbeat.js';
import { parseIncoming } from '../protocol/codec.js';
import { canAccess } from '../rbac/identity.js';

function clientIp(req) {
  const xf = req.headers['x-forwarded-for'];
  if (typeof xf === 'string' && xf) return xf.split(',')[0].trim();
  return req.socket?.remoteAddress || 'unknown';
}

export class ConnectionGateway {
  constructor({ store, state, router, scheduler, log = () => {} }) {
    this.store = store;
    this.state = state;
    this.router = router;
    this.scheduler = scheduler;
    this.log = log;
    this.registry = new ConnectionRegistry({ state, log });
    this.limiter = new RateLimiter();
    this.heartbeat = new HeartbeatMonitor({ registry: this.registry, state, router, log });
    this.agentWss = new WebSocketServer({ noServer: true, maxPayload: CONFIG.MAX_PAYLOAD });
    this.adminWss = new WebSocketServer({ noServer: true, maxPayload: CONFIG.MAX_PAYLOAD });
    this._wire();
  }

  /** 挂到 http.Server 的 upgrade（并存：只处理自己的两个路径，其余交还现役）。 */
  attach(server) {
    server.on('upgrade', (req, socket, head) => {
      let u;
      try { u = new URL(req.url, 'http://127.0.0.1'); }
      catch { socket.destroy(); return; }
      if (u.pathname === CONFIG.PATH_AGENT) {
        this.agentWss.handleUpgrade(req, socket, head, (ws) => this.agentWss.emit('connection', ws, req));
        return;
      }
      if (u.pathname === CONFIG.PATH_ADMIN) {
        this.adminWss.handleUpgrade(req, socket, head, (ws) => this.adminWss.emit('connection', ws, req));
        return;
      }
      // 不认的路径：不 destroy（可能同一端口还挂了别的服务），交给后续监听器
      this.log(`[gateway] 忽略非本服务的 upgrade：${u.pathname}`);
    });
    return this;
  }

  _wire() {
    // ── 被控端 /ws/agent ────────────────────────────────────────────
    this.agentWss.on('connection', (ws, req) => {
      const rip = clientIp(req);
      const deadline = setTimeout(() => {
        if (!ws.__agent) {
          this.log(`[gateway] 被控端握手超时 ip=${rip}`);
          try { ws.close(4002, 'handshake timeout'); } catch { /* 已断 */ }
        }
      }, CONFIG.HANDSHAKE_TIMEOUT_MS);
      deadline.unref?.();

      ws.on('message', async (data, isBinary) => {
        if (!ws.__agent) {
          if (isBinary) { sndErr(ws, 'AUTH_REQUIRED', '握手期不接受二进制帧'); return; }
          const rec = await handleAgentHandshake(ws, data, {
            registry: this.registry, limiter: this.limiter, rip, log: this.log, store: this.store,
          });
          if (rec) {
            clearTimeout(deadline);
            this.heartbeat.start(ws, rec.uid);
            // 上线通知：给所有管理端推设备表变更
            for (const { ws: aws } of this.registry.listAdmins())
              snd(aws, 'devices-changed', { uid: rec.uid, online: true });
          }
          return;
        }
        this.heartbeat.touch(ws);
        const rec = ws.__agent;

        // ★ 二进制帧：**不解析内容**，直接交给路由层零拷贝透传给订阅者
        if (isBinary) { this.router.relayBinary(rec, data); return; }

        const p = parseIncoming(data.toString('utf8'));
        if (!p.ok) { sndErr(ws, p.code, p.detail); return; }
        if (p.type === 'heartbeat') {
          await this.heartbeat.note(rec.uid);
          // 心跳也是状态上行，转发给订阅者（协议级 Ping 由 ws 库自动回 Pong）
          this.router.forwardUplink(rec, p);
          return;
        }
        // 条件触发（噪音等）：交给调度引擎判定，不影响原样转发
        if (p.type === 'event' && p.payload && typeof p.payload.value === 'number') {
          this.scheduler?.onSample({
            uid: rec.uid, schoolId: rec.schoolId, classId: rec.classId,
            type: p.payload.metric || p.type, value: p.payload.value,
          }).catch((e) => this.log(`[scheduler] onSample 异常：${e.message}`));
        }
        this.router.forwardUplink(rec, p);
      });
      ws.on('ping', () => this.heartbeat.touch(ws));   // 协议级活动也算活着
      ws.on('close', () => {
        clearTimeout(deadline);
        if (ws.__agent) this.heartbeat.stop(ws, ws.__agent.uid, 'closed');
      });
      ws.on('error', () => { /* close 会兜底 */ });
    });

    // ── 管理端 /ws/admin ────────────────────────────────────────────
    this.adminWss.on('connection', (ws, req) => {
      const rip = clientIp(req);
      const deadline = setTimeout(() => {
        if (!ws.__ident) { try { ws.close(4006, 'auth timeout'); } catch { /* 已断 */ } }
      }, CONFIG.HANDSHAKE_TIMEOUT_MS);
      deadline.unref?.();

      ws.on('message', async (data, isBinary) => {
        if (isBinary) { sndErr(ws, 'BAD_PAYLOAD', '管理端不接受二进制帧'); return; }
        if (!ws.__ident) {
          const ident = await handleAdminHandshake(ws, data, {
            registry: this.registry, store: this.store, log: this.log,
          });
          if (ident) clearTimeout(deadline);
          return;
        }
        const p = parseIncoming(data.toString('utf8'));
        if (!p.ok) { sndErr(ws, p.code, p.detail); return; }
        const ident = ws.__ident;

        if (p.type === 'subscribe') {
          const uid = String(p.payload?.uid || '');
          if (!uid) { sndErr(ws, 'BAD_PAYLOAD', 'subscribe 缺 uid'); return; }
          this.router.subscribe(ws, uid, ident);
          return;
        }
        if (p.type === 'unsubscribe') {
          this.router.unsubscribe(ws, String(p.payload?.uid || ''));
          return;
        }
        if (p.type === 'instruction' || p.type === 'command') {
          const c = p.payload || {};
          const schoolId = String(c.schoolId || ident.tenantId || 'tn_default');
          const classId = String(c.classId || '');
          // ★ 越权在 router 内会再查一次（不信任网关）
          const res = await this.router.sendInstruction(ident, {
            uid: c.uid || '', schoolId, classId,
            action: c.action, params: c.params || {}, id: p.id,
          });
          if (!res.ok) sndErr(ws, 'DEVICE_OFFLINE', res.reason || '下发失败');
          else snd(ws, 'instruction-ack', { id: res.id, sent: res.sent }, p.id);
          return;
        }
        if (p.type === 'devices') {
          const { filterDevices: fd, maskDevice } = await import('../rbac/identity.js');
          // 系统身份遍历全部学校；人的身份只查自己租户（与 auth.js 初始推送同口径）
          let all;
          if (ident.tenantBypass) {
            all = [];
            for (const s of await this.store.listSchools())
              all.push(...(await this.store.listDevices(s.id, null)));
          } else {
            all = await this.store.listDevices(schoolIdOf(ident), null);
          }
          snd(ws, 'devices', { devices: fd(ident, all).map((d) => maskDevice(ident, d)) });
          return;
        }
        sndErr(ws, 'UNKNOWN_TYPE', `管理端消息类型不认识：${p.type}`);
      });
      ws.on('close', () => {
        clearTimeout(deadline);
        this.registry.removeAdmin(ws);
        this.router.dropAdmin(ws);
      });
      ws.on('error', () => { /* close 兜底 */ });
    });
  }

  snapshot() {
    return {
      ...this.registry.snapshot(),
      router: this.router.statsSnapshot(),
      scheduler: this.scheduler?.statsSnapshot?.() || null,
    };
  }
  close() {
    this.heartbeat.stopAll();
    this.agentWss.close(); this.adminWss.close();
  }
}

function schoolIdOf(ident) { return ident.tenantId || 'tn_default'; }
