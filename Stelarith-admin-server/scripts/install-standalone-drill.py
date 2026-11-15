#!/usr/bin/env python3
# 真机独立装一份：在仓库**外**的独立目录重建一个可运行副本，用 start.py --check --strict
# 校验 .env 就绪、起服、写业务、热备份、删库、快照恢复、重启回读。
#
# 为什么不是直接拷工作区：工作区里另有 7 个文件是别人未提交的 WIP，拷过去等于把
# 半成品当成品安装。本脚本从 **git HEAD blob** 重建，再叠加本批明确改过的 4 个文件。
# 全程 subprocess 起 node / git，不拼 shell、不起 cmd、不碰现役 8788。
import json, os, pathlib, shutil, subprocess, sys, time, urllib.error, urllib.request

ROOT = pathlib.Path(__file__).resolve().parents[2]
SRC = ROOT / 'Stelarith-admin-server'
INSTALL = pathlib.Path('D:/Stelarith/_demo/_install_drill/standalone')
PORT = 18903
BASE = 'http://127.0.0.1:%d' % PORT
ADMIN = 'inst-admin-token-0123456789abcdef0123456789abcdef'
AGENT = 'inst-agent-token-0123456789abcdef0123456789abcdef'
JWT = 'inst-jwt-secret-0123456789abcdef0123456789abcdef'
LOCAL = 'inst-local-secret-0123456789abcdef0123456789abcdef'
OVERLAY = ['src/server.js', 'src/store/pg-adapter.js', 'src/store/redis-adapter.js', 'src/store/schema.sql']
PASS = 0
FAILS = []
PROC = None
OUTFH = None
ERRFH = None


def ok(name, cond, extra=''):
    global PASS
    if cond:
        PASS += 1
        print('  PASS ' + name)
    else:
        FAILS.append(name + (' | ' + str(extra)[:260] if extra else ''))
        print('  FAIL ' + name + (' | ' + str(extra)[:260] if extra else ''))


def base_env():
    e = dict(os.environ)
    for k in ('NODE_TEST_CONTEXT', 'ADMIN_DB_FILE', 'ADMIN_DB_DISABLE', 'ADMIN_PG_DSN', 'ADMIN_REDIS_URL'):
        e.pop(k, None)
    e['PYTHONIOENCODING'] = 'utf-8'
    return e


def run(args, cwd=None, timeout=300, env=None):
    q = subprocess.run(args, cwd=cwd, capture_output=True, env=env or base_env(), timeout=timeout)
    return q.returncode, (q.stdout or b'').decode('utf-8', 'replace'), (q.stderr or b'').decode('utf-8', 'replace')


def git(args):
    return run(['git', '-c', 'core.quotepath=false'] + args, cwd=str(ROOT), timeout=120)


def build_tree():
    if INSTALL.parent.exists():
        shutil.rmtree(INSTALL.parent, ignore_errors=True)
    INSTALL.mkdir(parents=True, exist_ok=True)
    rc, out, err = git(['ls-tree', '-r', '--name-only', 'HEAD', '--', 'Stelarith-admin-server'])
    if rc != 0:
        return False, 'git ls-tree 失败：' + err[-300:]
    files = [l for l in out.splitlines() if l.strip()]
    prefix = 'Stelarith-admin-server/'
    n = 0
    for rel in files:
        if not rel.startswith(prefix):
            continue
        inner = rel[len(prefix):]
        if inner.startswith('node_modules/') or inner.startswith('data/') or inner.startswith('logs/'):
            continue
        rc, blob, err = git(['show', 'HEAD:' + rel])
        if rc != 0:
            continue
        dest = INSTALL / inner
        dest.parent.mkdir(parents=True, exist_ok=True)
        dest.write_text(blob, encoding='utf-8')
        n += 1
    return True, n


def http(method, path, body=None, timeout=20):
    data = json.dumps(body, ensure_ascii=False).encode('utf-8') if body is not None else None
    h = {'authorization': 'Bearer ' + ADMIN, 'content-type': 'application/json'}
    req = urllib.request.Request(BASE + path, data=data, method=method, headers=h)
    try:
        with urllib.request.urlopen(req, timeout=timeout) as r:
            raw = r.read().decode('utf-8', 'replace')
            return r.status, (json.loads(raw) if raw else {})
    except urllib.error.HTTPError as e:
        raw = e.read().decode('utf-8', 'replace')
        try:
            return e.code, json.loads(raw)
        except Exception:
            return e.code, {}
    except Exception as e:
        return 0, {'error': str(e)}


def start():
    global PROC, OUTFH, ERRFH
    OUTFH = (INSTALL.parent / 'run.out.log').open('w', encoding='utf-8')
    ERRFH = (INSTALL.parent / 'run.err.log').open('w', encoding='utf-8')
    PROC = subprocess.Popen(['python', str(INSTALL / 'scripts' / 'start.py')], cwd=str(INSTALL),
                            env=base_env(), stdout=OUTFH, stderr=ERRFH)
    return PROC


def wait_health(timeout=50):
    t0 = time.time()
    while time.time() - t0 < timeout:
        if PROC is not None and PROC.poll() is not None:
            return False
        s, b = http('GET', '/health', timeout=2)
        if s == 200 and b.get('ok') is True:
            return True
        time.sleep(0.4)
    return False


def stop():
    global OUTFH, ERRFH, PROC
    if PROC is not None and PROC.poll() is None:
        # ★ start.py 只是父进程，真正的 node 是它的子进程：只 terminate 父进程会留下
        #   node 继续持有 admin.db（Windows 上表现为删库 WinError 32）。
        #   用 taskkill /T 整棵树一起收，再等文件句柄释放。这是程序调用，不是 shell。
        subprocess.run(['taskkill', '/PID', str(PROC.pid), '/T', '/F'], capture_output=True)
        try:
            PROC.wait(timeout=20)
        except subprocess.TimeoutExpired:
            PROC.kill()
            try:
                PROC.wait(timeout=5)
            except Exception:
                pass
        time.sleep(1.5)
    PROC = None
    for f in (OUTFH, ERRFH):
        try:
            if f:
                f.close()
        except Exception:
            pass


def main():
    good, info = build_tree()
    ok('从 git HEAD 重建安装树', good, info)
    if not good:
        return 1
    print('  安装树文件数=%s' % info)

    for rel in OVERLAY:
        src = SRC / rel
        dst = INSTALL / rel
        ok('叠加本批改动 ' + rel, src.exists())
        if src.exists():
            dst.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(src, dst)

    nm_src = SRC / 'node_modules'
    nm_dst = INSTALL / 'node_modules'
    if nm_src.exists():
        shutil.copytree(nm_src, nm_dst, dirs_exist_ok=True)
    ok('依赖已随包（node_modules）', (nm_dst / 'fastify').exists() and (nm_dst / 'ws').exists())

    for rel in ['scripts/start.py', 'scripts/check-deployment.py', 'scripts/standalone-drill.py',
                'scripts/load-drill.py', 'scripts/pm2-drill.py', 'scripts/pg-redis-drill.py']:
        s = SRC / rel
        if s.exists():
            (INSTALL / rel).parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(s, INSTALL / rel)
    ok('安装树带运维脚本', (INSTALL / 'scripts/start.py').exists())

    data = INSTALL / 'data'
    backups = INSTALL / 'backups'
    ota = INSTALL / 'ota'
    for d in (data, backups, ota):
        d.mkdir(parents=True, exist_ok=True)
    env_lines = [
        '# 独立部署 .env（演练生成，含强随机令牌；真实部署请自行生成并使用密钥库）',
        'ADMIN_HTTP_PORT=%d' % PORT,
        'ADMIN_HTTP_HOST=127.0.0.1',
        'ADMIN_WS_AGENT=/ws/agent',
        'ADMIN_WS_ADMIN=/ws/admin',
        'ADMIN_WS_VIEWER=/ws/viewer',
        'ADMIN_AGENT_TOKEN=' + AGENT,
        'ADMIN_ADMIN_TOKEN=' + ADMIN,
        'ADMIN_JWT_SECRET=' + JWT,
        'ADMIN_LOCAL_TOKEN_SECRET=' + LOCAL,
        'ADMIN_DB_DIR=' + str(data).replace(chr(92), '/'),
        'ADMIN_DB_FILE=',
        'ADMIN_DB_BACKUP_DIR=' + str(backups).replace(chr(92), '/'),
        'ADMIN_DB_DISABLE=0',
        'ADMIN_STORE_STRICT=1',
        'ADMIN_PG_DSN=',
        'ADMIN_REDIS_URL=',
        'ADMIN_OTA_DIR=' + str(ota).replace(chr(92), '/'),
        'ADMIN_LOG_LEVEL=warn',
        '',
    ]
    (INSTALL / '.env').write_text(chr(10).join(env_lines), encoding='utf-8')
    ok('.env 已生成', (INSTALL / '.env').exists())

    envtxt = (INSTALL / '.env').read_text(encoding='utf-8')
    ok('.env 不含 dev 默认令牌', 'dev-admin' not in envtxt and 'dev-local' not in envtxt)

    hits = []
    for p in (INSTALL / 'src').rglob('*'):
        if p.is_file() and p.suffix in ('.js', '.mjs', '.cjs', '.sql'):
            try:
                t = p.read_text(encoding='utf-8', errors='replace')
            except Exception:
                continue
            if 'D:/Stelarith/Stelarith-xingjikong-qt' in t or 'D:\\Stelarith\\Stelarith-xingjikong-qt' in t:
                hits.append(p.name)
    ok('安装树 src 不含父仓绝对路径', not hits, hits)

    rc, out, err = run(['python', 'scripts/check-deployment.py'], cwd=str(INSTALL), timeout=120)
    ok('安装树自检 exit 0', rc == 0, (out + err)[-500:])

    rc, out, err = run(['python', 'scripts/start.py', '--check', '--strict'], cwd=str(INSTALL), timeout=120)
    ok('start.py --check --strict exit 0', rc == 0, (out + err)[-400:])

    start()
    ok('start.py 起服 /health 200', wait_health())
    s, st = http('GET', '/api/dev/status')
    ok('后端是 sqlite', s == 200 and st.get('backend') == 'sqlite', st.get('backend'))
    ok('库落在安装树内', str(INSTALL).replace(chr(92), '/').split('/')[-1] in str(st.get('dbFile', '')), st.get('dbFile'))

    s, r = http('POST', '/api/schools', {'id': 'inst-school', 'name': '安装演练校'})
    ok('建租户', s == 200 and r.get('ok') is True, r)
    s, r = http('POST', '/api/classes', {'schoolId': 'inst-school', 'class_id': 'inst-01', 'name': '安装演练班'})
    ok('建班级', s == 200 and r.get('ok') is True, r)
    s, r = http('POST', '/api/devices', {'schoolId': 'inst-school', 'class_id': 'inst-01', 'id': 'inst-dev-1', 'name': '安装演练设备'})
    ok('写设备', s == 200 and r.get('ok') is True, r)

    s, bk = http('POST', '/api/dev/backup', {})
    path = str(bk.get('backup', {}).get('path', ''))
    ok('热备份默认落安装树 backups 目录', s == 200 and 'backups' in path and path.endswith('.db'), path)
    snap = pathlib.Path(path)
    ok('快照文件真实存在', snap.exists() and snap.stat().st_size > 0)
    stop()

    dbf = data / 'admin.db'
    ok('库文件在 data 目录', dbf.exists())
    for n in ['admin.db', 'admin.db-wal', 'admin.db-shm']:
        q = data / n
        for attempt in range(20):
            if not q.exists():
                break
            try:
                q.unlink()
                break
            except PermissionError:
                # 句柄释放有延迟（Windows 事实），最多等 10 秒，不假装已删。
                time.sleep(0.5)
        ok('删除 ' + n, not q.exists())
    ok('库已删', not dbf.exists())
    shutil.copyfile(snap, dbf)
    ok('快照已放回', dbf.exists() and dbf.stat().st_size == snap.stat().st_size)

    start()
    ok('恢复后起服 /health 200', wait_health())
    s, r = http('GET', '/api/devices?schoolId=inst-school')
    ok('恢复后设备仍在', s == 200 and any(d.get('id') == 'inst-dev-1' for d in r.get('devices', [])), r)
    s, h = http('GET', '/api/dev/health')
    ok('恢复后库完整性 ok', s == 200 and h.get('health', {}).get('integrity') == 'ok', h.get('health'))
    stop()
    return 1 if FAILS else 0


RC = 1
try:
    RC = main()
finally:
    stop()
print('INSTALL ROOT ' + str(INSTALL))
print('INSTALL PASS %d / FAIL %d' % (PASS, len(FAILS)))
for f in FAILS:
    print('INSTALL_FAIL ' + f)
sys.exit(RC)
