// Redis 状态适配器（裁决：留接口、先不装服务）。
// 只接管三样实时态：设备在线表 / 心跳时间戳 / Token 黑名单。
// 六表结构化数据仍走 store（PG 或内存），职责不混。

export class RedisState {
  constructor(url) { this.url = url; this.client = null; }
  async init() {
    const { default: Redis } = await import('ioredis');
    this.client = new Redis(this.url, { lazyConnect: true, connectTimeout: 3000, maxRetriesPerRequest: 1 });
    await this.client.connect();
    await this.client.ping();
  }
  async setOnline(uid, meta) {
    if (meta === null) await this.client.hdel('online', uid);
    else await this.client.hset('online', uid, JSON.stringify(meta));
  }
  async getOnline(uid) {
    const s = await this.client.hget('online', uid);
    return s ? JSON.parse(s) : null;
  }
  async listOnline() {
    const all = await this.client.hgetall('online');
    return Object.entries(all).map(([uid, s]) => ({ uid, ...JSON.parse(s) }));
  }
  async setHeartbeat(uid, at) { await this.client.hset('heartbeat', uid, String(at)); }
  async getHeartbeat(uid) { return Number(await this.client.hget('heartbeat', uid)) || 0; }
  async blacklistToken(token, untilMs) {
    await this.client.set(`bl:${token}`, '1', 'PX', Math.max(1, untilMs - Date.now()));
  }
  async isTokenBlacklisted(token) { return (await this.client.exists(`bl:${token}`)) > 0; }
  /** 收口连接：quit 优雅断开，失败再 disconnect，绝不让句柄挂着。 */
  async close() {
    const c = this.client;
    this.client = null;
    if (!c) return;
    try { await c.quit(); } catch { try { c.disconnect(); } catch { /* 已断 */ } }
  }
  kind() { return 'redis'; }
}
