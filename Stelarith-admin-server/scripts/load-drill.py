#!/usr/bin/env python3
# 并发压测：隔离端口 18902 + 隔离 SQLite 库，模拟 1 校 60 班 300 设备并发读写。
# 不碰现役 8788、不重启任何在跑服务；全程 subprocess 起 node，不拼 shell。
import json, os, pathlib, shutil, statistics, subprocess, sys, time, urllib.error, urllib.request
from concurrent.futures import ThreadPoolExecutor

A = pathlib.Path(__file__).resolve().parents[1]
DRILL = pathlib.Path('D:/Stelarith/_demo/_load_drill')
PORT = 18902
BASE = 'http://127.0.0.1:%d' % PORT
ADMIN = 'load-drill-admin-token-0123456789abcdef0123456789abcdef'
AGENT = 'load-drill-agent-token-0123456789abcdef0123456789abcdef'
H = {'authorization': 'Bearer ' + ADMIN, 'content-type': 'application/json'}
SCHOOL = 'load-school'
CLASSES = 60
DEV_PER_CLASS = 5
WORKERS = 32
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
        FAILS.append(name + (' | ' + str(extra)[:240] if extra else ''))
        print('  FAIL ' + name + (' | ' + str(extra)[:240] if extra else ''))


def http(method, path, body=None, timeout=30, headers=None):
    data = json.dumps(body, ensure_ascii=False).encode('utf-8') if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method, headers=headers or H)
    t0 = time.time()
    try:
        with urllib.request.urlopen(req, timeout=timeout) as r:
            raw = r.read().decode('utf-8', 'replace')
            return r.status, (json.loads(raw) if raw else {}), time.time() - t0
    except urllib.error.HTTPError as e:
        raw = e.read().decode('utf-8', 'replace')
        try:
            return e.code, json.loads(raw), time.time() - t0
        except Exception:
            return e.code, {}, time.time() - t0
    except Exception as e:
        return 0, {'error': str(e)}, time.time() - t0


def env_for(dbdir):
    env = dict(os.environ)
    for k in ('NODE_TEST_CONTEXT', 'ADMIN_DB_FILE', 'ADMIN_DB_DISABLE', 'ADMIN_PG_DSN', 'ADMIN_REDIS_URL'):
        env.pop(k, None)
    env.update({
        'ADMIN_HTTP_PORT': str(PORT), 'ADMIN_HTTP_HOST': '127.0.0.1',
        'ADMIN_ADMIN_TOKEN': ADMIN, 'ADMIN_AGENT_TOKEN': AGENT,
        'ADMIN_JWT_SECRET': 'load-drill-jwt-secret-0123456789abcdef',
        'ADMIN_LOCAL_TOKEN_SECRET': 'load-drill-local-secret-0123456789abcdef',
        'ADMIN_DB_DIR': str(dbdir), 'ADMIN_DB_BACKUP_DIR': str(DRILL / 'snapshots'),
        'ADMIN_STORE_STRICT': '1', 'ADMIN_LOG_LEVEL': 'error',
        'PYTHONIOENCODING': 'utf-8',
    })
    return env


def start(dbdir):
    global PROC, OUTFH, ERRFH
    OUTFH = (DRILL / 'server.out.log').open('w', encoding='utf-8')
    ERRFH = (DRILL / 'server.err.log').open('w', encoding='utf-8')
    PROC = subprocess.Popen(['node', 'src/server.js'], cwd=str(A), env=env_for(dbdir),
                            stdout=OUTFH, stderr=ERRFH)
    return PROC


def wait_health(timeout=40):
    t0 = time.time()
    while time.time() - t0 < timeout:
        if PROC.poll() is not None:
            return False
        s, b, _ = http('GET', '/health', timeout=2)
        if s == 200 and b.get('ok') is True:
            return True
        time.sleep(0.3)
    return False


def stop():
    global OUTFH, ERRFH
    if PROC is not None and PROC.poll() is None:
        PROC.terminate()
        try:
            PROC.wait(timeout=15)
        except subprocess.TimeoutExpired:
            PROC.kill()
            PROC.wait(timeout=5)
    for f in (OUTFH, ERRFH):
        try:
            if f:
                f.close()
        except Exception:
            pass


def pct(vals, p):
    if not vals:
        return 0.0
    s = sorted(vals)
    k = min(len(s) - 1, max(0, int(round((p / 100.0) * (len(s) - 1)))))
    return s[k] * 1000.0


def main():
    if DRILL.exists():
        shutil.rmtree(DRILL, ignore_errors=True)
    DRILL.mkdir(parents=True)
    dbdir = DRILL / 'data'
    start(dbdir)
    ok('隔离实例起服 /health 200', wait_health())
    s, st, _ = http('GET', '/api/dev/status')
    ok('后端是 sqlite', s == 200 and st.get('backend') == 'sqlite', st.get('backend'))
    ok('缓存是内存（未配 Redis）', s == 200 and st.get('cache') == 'memory', st.get('cache'))
    ok('库在隔离目录', 'load_drill' in str(st.get('dbFile', '')), st.get('dbFile'))

    s, r, _ = http('POST', '/api/schools', {'id': SCHOOL, 'name': '压测校'})
    ok('建租户', s == 200 and r.get('ok') is True, r)

    class_ids = ['lc-%02d' % i for i in range(CLASSES)]
    t0 = time.time()
    with ThreadPoolExecutor(max_workers=WORKERS) as ex:
        cres = list(ex.map(lambda cid: http('POST', '/api/classes',
                                          {'schoolId': SCHOOL, 'class_id': cid, 'name': '压测班 ' + cid}),
                           class_ids))
    cdur = time.time() - t0
    cbad = [(s, b) for s, b, _ in cres if s != 200]
    ok('60 个班并发创建全部 200', not cbad, cbad[:3])
    ok('班级创建无 5xx', not any(500 <= s < 600 for s, _, _ in cres), [s for s, _, _ in cres if s >= 500][:5])

    devs = []
    for cid in class_ids:
        for j in range(DEV_PER_CLASS):
            devs.append((cid, 'ld-%s-%02d' % (cid, j)))
    t0 = time.time()
    with ThreadPoolExecutor(max_workers=WORKERS) as ex:
        dres = list(ex.map(lambda t: http('POST', '/api/devices',
                                        {'schoolId': SCHOOL, 'class_id': t[0], 'id': t[1], 'name': '压测设备 ' + t[1]}),
                           devs))
    ddur = time.time() - t0
    dbad = [(s, b) for s, b, _ in dres if s != 200]
    ok('300 台设备并发写入全部 200', not dbad, dbad[:3])
    ok('设备写入无 5xx', not any(500 <= s < 600 for s, _, _ in dres))

    tgt = devs[0][1]
    t0 = time.time()
    with ThreadPoolExecutor(max_workers=WORKERS) as ex:
        lres = list(ex.map(lambda i: http('POST', '/api/local-token',
                                         {'schoolId': SCHOOL, 'uid': tgt, 'perms': ['device:view']}),
                           range(300)))
    ldur = time.time() - t0
    lbad = [(s, b) for s, b, _ in lres if s != 200]
    ok('300 次本地令牌签发全部 200', not lbad, lbad[:3])
    ok('签发出的令牌非空', all((b.get('token') or '') for s, b, _ in lres if s == 200))

    t0 = time.time()
    with ThreadPoolExecutor(max_workers=WORKERS) as ex:
        qres = list(ex.map(lambda i: http('POST', '/api/dev/query',
                                          {'sql': 'SELECT COUNT(*) AS n FROM devices'}),
                           range(300)))
    qdur = time.time() - t0
    qbad = [(s, b) for s, b, _ in qres if s != 200]
    ok('300 次只读 SQL 并发全部 200', not qbad, qbad[:3])
    rows = [b.get('rows', [{}])[0].get('n') for s, b, _ in qres if s == 200]
    ok('只读 SQL 每次都看到 300 行（写已落库）', rows and all(v == 300 for v in rows), sorted(set(rows))[:5])

    s, r, _ = http('GET', '/api/devices?schoolId=' + SCHOOL)
    ok('回读设备 300 行', s == 200 and len(r.get('devices', [])) == 300, len(r.get('devices', [])))
    s, r, _ = http('GET', '/api/classes?schoolId=' + SCHOOL)
    ok('回读班级 60 行', s == 200 and len(r.get('classes', [])) == 60, len(r.get('classes', [])))
    s, e, _ = http('GET', '/api/events?limit=1000')
    kinds = [x.get('kind') for x in e.get('events', [])]
    ok('审计里 local-token >= 300', kinds.count('local-token') >= 300, kinds.count('local-token'))
    ok('审计里 dev:query >= 300', kinds.count('dev:query') >= 300, kinds.count('dev:query'))
    s, h, _ = http('GET', '/api/dev/health')
    ok('库完整性 ok', s == 200 and h.get('health', {}).get('integrity') == 'ok', h.get('health'))
    s, st2, _ = http('GET', '/api/dev/stats')
    ok('页数与 integrity 可读', s == 200 and st2.get('stats', {}).get('integrity') == 'ok')

    allt = [d for _, _, d in cres] + [d for _, _, d in dres] + [d for _, _, d in lres] + [d for _, _, d in qres]
    ok('全部请求无 5xx', not any(500 <= s < 600 for s, _, _ in cres + dres + lres + qres))
    print('LOAD 请求总数=%d（班 %d / 设备 %d / 令牌 %d / SQL %d）' % (len(allt), len(cres), len(dres), len(lres), len(qres)))
    print('LOAD p50=%.1fms p95=%.1fms max=%.1fms' % (pct(allt, 50), pct(allt, 95), pct(allt, 99)))
    print('LOAD 阶段耗时 班=%.2fs 设备=%.2fs 令牌=%.2fs SQL=%.2fs' % (cdur, ddur, ldur, qdur))
    ok('并发下 p95 在 2s 内', pct(allt, 95) < 2000.0, pct(allt, 95))
    return 1 if FAILS else 0


RC = 1
try:
    RC = main()
finally:
    stop()
print('LOAD PASS %d / FAIL %d' % (PASS, len(FAILS)))
for f in FAILS:
    print('LOAD_FAIL ' + f)
sys.exit(RC)
