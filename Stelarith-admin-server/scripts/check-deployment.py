# 独立部署就绪自检（静态；不连生产、不重启任何在跑服务）。
# 判据只从项目真源取：config.js / store/index.js / .env.example /
#   ecosystem.config.cjs / .gitignore / server.js / scripts/start.py。
# 用户 m30311「不用cmd，用python」：本脚本纯 Python，不拼 shell。
import sys, re, pathlib
A = pathlib.Path(__file__).resolve().parents[1]
STRICT = '--strict' in sys.argv
PASS = 0
FAIL = 0

def ok(name, cond, extra=''):
    global PASS, FAIL
    if cond:
        PASS += 1
        print('  PASS ' + name)
    else:
        FAIL += 1
        print('  FAIL ' + name + (' | ' + str(extra) if extra else ''))

def txt(rel):
    p = A / rel
    return p.read_text(encoding='utf-8', errors='replace') if p.exists() else ''

env = txt('.env.example')
cfg = txt('src/config.js')
store = txt('src/store/index.js')
eco = txt('ecosystem.config.cjs')
gitignore = txt('.gitignore')
server = txt('src/server.js')
keys = ['ADMIN_HTTP_PORT','ADMIN_HTTP_HOST','ADMIN_WS_AGENT','ADMIN_WS_ADMIN','ADMIN_WS_VIEWER',
        'ADMIN_AGENT_TOKEN','ADMIN_ADMIN_TOKEN','ADMIN_JWT_SECRET','ADMIN_LOCAL_TOKEN_SECRET',
        'ADMIN_DB_DIR','ADMIN_DB_FILE','ADMIN_DB_BACKUP_DIR','ADMIN_DB_DISABLE','ADMIN_STORE_STRICT',
        'ADMIN_PG_DSN','ADMIN_REDIS_URL','ADMIN_OTA_DIR','ADMIN_LOG_LEVEL']
print('[deploy] 独立部署就绪自检' + ('（严格模式）' if STRICT else ''))
ok('.env.example 存在', bool(env))
ok('.env.example 列出全部 18 个配置键', all((k + '=') in env for k in keys),
   [k for k in keys if (k + '=') not in env])
ok('.env.example 不再谎称自动回落内存', '自动回落内存' not in env)
ok('.env.example 指明 .env 由 start.py 注入', 'start.py' in env)
ok('默认端口不是现役 8788', "int('ADMIN_HTTP_PORT', 8855)" in cfg)
ok('默认库是文件库 admin.db', "join(defaultDbDir(), 'admin.db')" in store)
ok('defaultBackupDir 真正读 ADMIN_DB_BACKUP_DIR',
   'ADMIN_DB_BACKUP_DIR' in store.split('export function defaultBackupDir', 1)[-1][:400])
ok('server.js 装配了跨租户 preHandler 闸', 'installTenantGuard(app)' in server)
ok('PM2 单实例 fork（SQLite 单写者）', 'instances: 1' in eco and "exec_mode: 'fork'" in eco)
ok('PM2 生产强制 STORE_STRICT', "ADMIN_STORE_STRICT: '1'" in eco)
ok('.gitignore 忽略 .env 与 data/', '.env' in gitignore and 'data/' in gitignore)
ok('启动器 scripts/start.py 存在', (A / 'scripts/start.py').exists())
ok('启动器支持 --check 就绪自检', "'--check' in sys.argv" in txt('scripts/start.py'))
ok('演练 scripts/standalone-drill.py 存在', (A / 'scripts/standalone-drill.py').exists())
ok('演练 scripts/install-standalone-drill.py 存在', (A / 'scripts/install-standalone-drill.py').exists())
ok('演练 scripts/load-drill.py 存在', (A / 'scripts/load-drill.py').exists())
ok('演练 scripts/pm2-drill.py 存在', (A / 'scripts/pm2-drill.py').exists())
ok('演练 scripts/pg-redis-drill.py 存在', (A / 'scripts/pg-redis-drill.py').exists())
ok('备份加密脚本 scripts/backup-vault.mjs 存在', (A.parent / 'scripts' / 'backup-vault.mjs').exists())
ok('server.js 认 PM2 的 pm_exec_path（否则 online 但不 listen）',
   'process.env.pm_exec_path' in server)
ok('server.js 收口 PG/Redis 句柄（await store/state.close）',
   'await store.close()' in server and 'typeof state.close' in server)
pg = txt('src/store/pg-adapter.js')
ok('PG appendEvent 真写 events 表', 'INSERT INTO events' in pg)
ok('PG 有 close() 收口连接池', 'async close()' in pg)
ok('冒烟 tests/smoke.mjs 存在', (A / 'tests/smoke.mjs').exists())
ok('租户闸单测存在', (A / 'tests/tenant-guard.test.mjs').exists())
forbidden = ['CENTRAL_URL','MASTER_SERVER_URL','UPSTREAM_CLOUD_URL','CROSS_CLOUD_CONTROL','CLOUD_CONTROL_BASE']
ok('config.js 没有跨实例控制通道（每实例自治）', not any(k in cfg for k in forbidden))
ok('config.js 没有硬编码 64 位十六进制令牌', re.search('[0-9a-fA-F]{64}', cfg) is None)
if STRICT:
    import os
    need = ['ADMIN_AGENT_TOKEN','ADMIN_ADMIN_TOKEN','ADMIN_JWT_SECRET']
    missing = [k for k in need if not os.environ.get(k) or os.environ[k].startswith('dev-')]
    ok('严格模式：三个生产令牌已注入且非 dev 默认值', not missing, missing)
    ok('严格模式：ADMIN_STORE_STRICT 已开', os.environ.get('ADMIN_STORE_STRICT','') in ('1','true','yes'))
print('[deploy] 结果：' + str(PASS) + ' 通过 / ' + str(FAIL) + ' 失败')
sys.exit(1 if FAIL else 0)
