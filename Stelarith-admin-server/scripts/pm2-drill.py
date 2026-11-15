#!/usr/bin/env python3
# PM2 隔离演练：把 pm2 装进 _demo/_pm2_home（不进仓库 node_modules），
# 用一份形状与仓库 ecosystem.config.cjs 相同的隔离配置起停一次，验证进程管理链路。
# 绝不碰系统 PM2（PM2_HOME 指到隔离目录），不碰现役 8788。
import json, os, pathlib, shutil, subprocess, sys, time, urllib.error, urllib.request

A = pathlib.Path(__file__).resolve().parents[1]
ROOT = pathlib.Path('D:/Stelarith/_demo/_pm2_home')
PM2_HOME = ROOT / '.pm2'
LOGS = ROOT / 'logs'
DB = ROOT / 'data'
PORT = 18901
BASE = 'http://127.0.0.1:%d' % PORT
ADMIN = 'pm2-drill-admin-token-0123456789abcdef0123456789abcdef'
AGENT = 'pm2-drill-agent-token-0123456789abcdef0123456789abcdef'
PASS = 0
FAILS = []


def ok(name, cond, extra=''):
    global PASS
    if cond:
        PASS += 1
        print('  PASS ' + name)
    else:
        FAILS.append(name + (' | ' + str(extra)[:240] if extra else ''))
        print('  FAIL ' + name + (' | ' + str(extra)[:240] if extra else ''))


def env():
    e = dict(os.environ)
    for k in ('NODE_TEST_CONTEXT', 'ADMIN_DB_FILE', 'ADMIN_PG_DSN', 'ADMIN_REDIS_URL'):
        e.pop(k, None)
    e.update({'PM2_HOME': str(PM2_HOME), 'PM2_SILENT': '1', 'PYTHONIOENCODING': 'utf-8',
              'npm_config_registry': 'https://registry.npmmirror.com'})
    return e


def run(args, cwd=None, timeout=300):
    q = subprocess.run(args, cwd=cwd, capture_output=True, env=env(), timeout=timeout)
    return q.returncode, (q.stdout or b'').decode('utf-8', 'replace'), (q.stderr or b'').decode('utf-8', 'replace')


def health(timeout=40):
    t0 = time.time()
    while time.time() - t0 < timeout:
        try:
            with urllib.request.urlopen(BASE + '/health', timeout=2) as r:
                if json.loads(r.read().decode('utf-8', 'replace')).get('ok') is True:
                    return True
        except Exception:
            pass
        time.sleep(0.4)
    return False


def not_health():
    try:
        with urllib.request.urlopen(BASE + '/health', timeout=2) as r:
            return r.status != 200
    except Exception:
        return True


def write_eco(path):
    d = json.dumps
    q = chr(39)
    nl = chr(10)
    lines = [
        'module.exports = {',
        '  apps: [{',
        '    name: ' + q + 'stelarith-admin-server-drill' + q + ',',
        '    script: ' + q + 'src/server.js' + q + ',',
        '    cwd: ' + d(str(A).replace(chr(92), '/')) + ',',
        '    interpreter: ' + q + 'node' + q + ',',
        '    instances: 1,',
        '    exec_mode: ' + q + 'fork' + q + ',',
        '    autorestart: true,',
        '    max_restarts: 10,',
        '    min_uptime: ' + q + '10s' + q + ',',
        '    restart_delay: 1500,',
        '    max_memory_restart: ' + q + '512M' + q + ',',
        '    env: {',
        '      NODE_ENV: ' + q + 'production' + q + ',',
        '      ADMIN_HTTP_PORT: ' + q + str(PORT) + q + ',',
        '      ADMIN_HTTP_HOST: ' + q + '127.0.0.1' + q + ',',
        '      ADMIN_ADMIN_TOKEN: ' + d(ADMIN) + ',',
        '      ADMIN_AGENT_TOKEN: ' + d(AGENT) + ',',
        '      ADMIN_JWT_SECRET: ' + q + 'pm2-drill-jwt-secret-0123456789abcdef' + q + ',',
        '      ADMIN_LOCAL_TOKEN_SECRET: ' + q + 'pm2-drill-local-secret-0123456789abcdef' + q + ',',
        '      ADMIN_DB_DIR: ' + d(str(DB).replace(chr(92), '/')) + ',',
        '      ADMIN_DB_BACKUP_DIR: ' + d(str(ROOT / 'snapshots').replace(chr(92), '/')) + ',',
        '      ADMIN_STORE_STRICT: ' + q + '1' + q + ',',
        '      ADMIN_LOG_LEVEL: ' + q + 'warn' + q + ',',
        '    },',
        '    out_file: ' + d(str(LOGS / 'out.log').replace(chr(92), '/')) + ',',
        '    error_file: ' + d(str(LOGS / 'err.log').replace(chr(92), '/')) + ',',
        '    merge_logs: true,',
        '    time: true,',
        '  }],',
        '};',
        '',
    ]
    path.write_text(nl.join(lines), encoding='utf-8')


def main():
    eco = (A / 'ecosystem.config.cjs').read_text(encoding='utf-8')
    ok('仓库配置为单实例', 'instances: 1' in eco)
    ok('仓库配置为 fork 模式', 'exec_mode: ' + chr(39) + 'fork' + chr(39) in eco)
    ok('仓库配置生产强制 STORE_STRICT', 'ADMIN_STORE_STRICT: ' + chr(39) + '1' + chr(39) in eco)

    if ROOT.exists():
        shutil.rmtree(ROOT, ignore_errors=True)
    for d in (ROOT, LOGS, DB):
        d.mkdir(parents=True, exist_ok=True)

    npm_cli = 'C:/Program Files/nodejs/node_modules/npm/bin/npm-cli.js'
    rc, out, err = run(['node', npm_cli, 'install', '--prefix', str(ROOT), '--no-audit', '--no-fund',
                        '--registry=https://registry.npmmirror.com', 'pm2@7.1.2'], timeout=600)
    ok('pm2 隔离安装成功', rc == 0, (err or out)[-400:])
    pm2_js = ROOT / 'node_modules' / 'pm2' / 'bin' / 'pm2'
    ok('隔离 pm2 可执行文件存在', pm2_js.exists(), str(pm2_js))
    if not pm2_js.exists():
        return 1

    def pm2(args, timeout=180):
        return run(['node', str(pm2_js)] + args, cwd=str(A), timeout=timeout)

    rc, out, err = pm2(['-v'])
    ok('隔离 pm2 版本可读', rc == 0 and bool(out.strip()), (out + err)[:200])

    eco_path = ROOT / 'ecosystem.config.cjs'
    write_eco(eco_path)
    ok('隔离 ecosystem 已生成', eco_path.exists())

    rc, out, err = pm2(['start', str(eco_path), '--only', 'stelarith-admin-server-drill'])
    ok('pm2 start 成功', rc == 0, (out + err)[-500:])
    ok('pm2 起服后 /health 200', health())

    rc, out, err = pm2(['jlist'])
    try:
        procs = json.loads(out)
    except Exception:
        procs = []
    one = procs[0] if procs else {}
    penv = one.get('pm2_env', {}) if isinstance(one, dict) else {}
    ok('pm2 jlist 有一个进程', len(procs) == 1, len(procs))
    ok('进程状态 online', penv.get('status') == 'online', penv.get('status'))
    ok('进程名正确', one.get('name') == 'stelarith-admin-server-drill', one.get('name'))
    ok('首启未崩溃重启', (penv.get('restart_time') or 0) == 0, penv.get('restart_time'))
    ok('进程 pid 有效', (one.get('pid') or 0) > 0, one.get('pid'))

    rc, out, err = pm2(['restart', 'stelarith-admin-server-drill'])
    ok('pm2 restart 成功', rc == 0, (out + err)[-400:])
    time.sleep(1.5)
    ok('重启后 /health 仍 200', health())
    rc, out, err = pm2(['jlist'])
    try:
        procs2 = json.loads(out)
    except Exception:
        procs2 = []
    r2 = (procs2[0].get('pm2_env', {}).get('restart_time') if procs2 else 0) or 0
    ok('重启计数已增长', r2 >= 1, r2)

    logtxt = ''
    for f in LOGS.glob('*.log'):
        logtxt += f.read_text(encoding='utf-8', errors='replace')
    ok('日志文件有内容', len(logtxt) > 0, len(logtxt))

    rc, out, err = pm2(['delete', 'stelarith-admin-server-drill'])
    ok('pm2 delete 成功', rc == 0, (out + err)[-400:])
    time.sleep(1.0)
    ok('删除后端口不再响应', not_health())
    rc, out, err = pm2(['kill'])
    ok('隔离 daemon 已退出', rc == 0, (out + err)[-300:])
    return 1 if FAILS else 0


RC = 1
try:
    RC = main()
finally:
    try:
        pj = ROOT / 'node_modules' / 'pm2' / 'bin' / 'pm2'
        if pj.exists():
            subprocess.run(['node', str(pj), 'kill'], capture_output=True, env=env(), timeout=90)
    except Exception:
        pass
print('PM2 PASS %d / FAIL %d' % (PASS, len(FAILS)))
for f in FAILS:
    print('PM2_FAIL ' + f)
sys.exit(RC)
