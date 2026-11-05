// PM2 进程管理骨架（用户方案「进程管理：PM2」）
// 裁决 stack_strictness=骨架留接口：本机单机即生产、未装 PM2，
// 这里只给可直接用的配置，不强依赖。生产部署时：
//   pm2 start ecosystem.config.cjs --env production
//   pm2 save && pm2 startup
//
// ⚠️ 与现役生产 Stelarith-cloud（8788）并存：本服务默认 8855，
//    不切流、不迁移；要上公网再单独规划 ingress，不要动现役隧道。

module.exports = {
  apps: [
    {
      name: 'stelarith-admin-server',
      script: 'src/server.js',
      cwd: __dirname,
      interpreter: 'node',
      instances: 1,             // WebSocket 有连接注册表，多实例需先接 Redis 共享状态
      exec_mode: 'fork',
      autorestart: true,
      max_restarts: 10,
      min_uptime: '10s',
      restart_delay: 3000,
      max_memory_restart: '512M',
      env: {
        NODE_ENV: 'development',
        ADMIN_HTTP_PORT: '8855',
        ADMIN_HTTP_HOST: '127.0.0.1',
      },
      env_production: {
        NODE_ENV: 'production',
        // 生产必填：ADMIN_JWT_SECRET / ADMIN_AGENT_TOKEN / ADMIN_ADMIN_TOKEN，
        // 以及可选 ADMIN_PG_DSN / ADMIN_REDIS_URL / ADMIN_STORE_STRICT=1。
        // 凭据走环境变量或密钥库，不写进本文件（git-secret-leak 红线）。
        ADMIN_STORE_STRICT: '1',
      },
      // 日志：PM2 默认落 ~/.pm2/logs；生产审计另见 /api/events 与 store 事件表。
      out_file: 'logs/admin-server-out.log',
      error_file: 'logs/admin-server-err.log',
      merge_logs: true,
      time: true,
    },
  ],
};
