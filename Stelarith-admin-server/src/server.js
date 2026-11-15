// 星集控 admin 后端 · 装配入口（用户方案五模块一步到位）
//
// 并存约束（裁决 backend_relation=另起新工程并存）：
//   · 默认端口 8790，与现役生产 Stelarith-cloud 8788 完全隔离，不切流、不迁移。
//   · /ws/agent 兼容现役被控端协议（v1 信封 / 旧扁平 / 二进制帧），见 protocol/codec.js。
//   · /ws/admin 是本线新管理端（后续 Stelarith-admin Qt/QML 桌面端连它）。
//   · PG/Redis/PM2 按裁决留接口、先不装服务；store/index.js 自动选实现。
//
// 启动：node src/server.js   （PM2 配置见 ecosystem.config.cjs）

import Fastify from 'fastify';
import { fileURLToPath } from 'node:url';
import { resolve } from 'node:path';
import { CONFIG } from './config.js';
import { createStore } from './store/index.js';
import { MessageRouter } from './router/index.js';
import { AutomationEngine, createBullAdapter } from './scheduler/index.js';
import { installMiddlewares } from './rbac/index.js';
import { installTenantGuard } from './rbac/tenant-guard.js';
import { ConnectionGateway } from './gateway/index.js';
import { registerRoutes } from './rest/routes.js';
import { registerClassApplyRoutes } from './rest/class-apply-routes.js';
import { registerDevRoutes } from './rest/dev-routes.js';

function log(msg) { console.log(`[admin-server] ${msg}`); }

export async function build({ port, host } = {}) {
  const { store, state, backends, dbFile } = await createStore({ log });

  // 先放一条默认租户，让六表/权限链在没有 PG 时也能冒烟（现役 DEFAULT_TENANT 同口径）
  await store.upsertSchool({ id: 'tn_default', name: '默认组织' });

  const app = Fastify({ logger: { level: CONFIG.LOG_LEVEL }, bodyLimit: CONFIG.MAX_PAYLOAD });
  installMiddlewares(app, { state });
  // 跨租户 body 闸：onRequest 阶段 req.body 还没解析，body 里的 schoolId 会溜过；
  // 在 preHandler 补一道，显式声明跨租户一律 403，不静默改写（见 rbac/tenant-guard.js）。
  installTenantGuard(app);

  const router = new MessageRouter({ registry: null, store, state, log });
  const scheduler = new AutomationEngine({ store, router, log });
  const gateway = new ConnectionGateway({ store, state, router, scheduler, log });
  // registry 在 gateway 内创建，router 需要它做订阅/下行定位 —— 装配回填
  router.registry = gateway.registry;

  await registerRoutes(app, { store, state, router, scheduler, gateway, CONFIG });
  // 班级创建申请 / 已创建绑定：独立路由组，不碰他线 WIP 的 rest/routes.js。
  await registerClassApplyRoutes(app, { store, state, CONFIG });
  // 开发者后台（数据库视图 / 只读 SQL / 热备份）：独立路由组，同样不碰 WIP 的 rest/routes.js。
  await registerDevRoutes(app, { store, state, backends, dbFile, gateway, CONFIG });

  // Fastify 自带 http.Server：用 app.server 交给 gateway 挂 upgrade。
  // ⚠️ 必须先 await app.ready()，否则路由表还没编译完成（Fastify 5 的 app.routing
  //    在 ready 之前不可用，直接 listen 会 404/挂空）。
  await app.ready();
  gateway.attach(app.server);

  const bull = await createBullAdapter({ redisUrl: CONFIG.REDIS_URL, log });
  if (bull) scheduler.bull = bull;   // 留接口：装了 Redis+ bullmq 才接管分布式队列

  scheduler.start();

  const listenPort = port || CONFIG.PORT;
  const listenHost = host || CONFIG.HOST;
  await new Promise((resolve, reject) => {
    app.server.once('error', reject);
    app.listen({ port: listenPort, host: listenHost }, (err) => err ? reject(err) : resolve());
  });
  const httpServer = app.server;
  log(`已监听 http://${listenHost}:${listenPort}  db=${backends.db} cache=${backends.cache}`);
  log(`WS 被控端 ${CONFIG.PATH_AGENT}（兼容现役协议） / 管理端 ${CONFIG.PATH_ADMIN}`);

  return {
    app, httpServer, store, state, router, scheduler, gateway, backends, dbFile,
    port: listenPort, host: listenHost,
    async close() {
      scheduler.stop(); gateway.close();
      await new Promise((r) => httpServer.close(r));
      await app.close();
      // 真库句柄在进程退出时收口（WAL 落盘 / PG 连接池 / Redis 客户端），
      // 内存实现无 close 方法。store 与 state 可能是两个对象（PG + Redis），都要关。
      if (store && typeof store.close === 'function') await store.close();
      if (state && state !== store && typeof state.close === 'function') await state.close();
    },
  };
}

// 直接运行时才监听（被测试 import 时不自动起）。
// ⚠️ PM2 fork 模式下 argv[1] 是 pm2 的 ProcessContainerFork.js，不是本文件；
//    只认 argv[1] 会让进程显示 online 却从不 listen（本批实测到的真缺陷）。
//    PM2 会把真实入口写进 env.pm_exec_path，故两个判据取或。
const SELF = fileURLToPath(import.meta.url);
const isDirect = (process.argv[1] && SELF === resolve(process.argv[1]))
  || (process.env.pm_exec_path && SELF === resolve(process.env.pm_exec_path));
if (isDirect) {
  build().catch((e) => { console.error('[admin-server] 启动失败：', e); process.exit(1); });
}
