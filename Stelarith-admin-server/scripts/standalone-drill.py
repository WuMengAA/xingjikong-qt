# 独立部署演练：真实进程 + 真实文件库 + 重启不丢 + 热备份 + 删库恢复。
# 全程 Python（subprocess 起 node，不起 cmd、不拼 shell），只在隔离目录造文件。
# 隔离端口 18892 / 隔离库目录；不碰现役 8788，不重启任何在跑服务。
import os, sys, json, time, shutil, pathlib, subprocess, urllib.request, urllib.error

A = pathlib.Path(__file__).resolve().parents[1]
DRILL = pathlib.Path(os.environ.get('DRILL_ROOT') or 'D:/Stelarith/_demo/standalone_root')
PORT = 18892
BASE = 'http://127.0.0.1:' + str(PORT)
ADMIN = 'drill-admin-token'
AGENT = 'drill-agent-token'
H = {'authorization': 'Bearer ' + ADMIN, 'content-type': 'application/json'}
PASS = 0
FAIL = 0
PROCS = []

def ok(name, cond, extra=''):
    global PASS, FAIL
    if cond:
        PASS += 1
        print('  PASS ' + name)
    else:
        FAIL += 1
        print('  FAIL ' + name + (' | ' + str(extra)[:240] if extra else ''))

def http(method, path, body=None, headers=None, timeout=10):
    data = json.dumps(body, ensure_ascii=False).encode('utf-8') if body is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method, headers=headers or H)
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
    except Exception:
        return 0, {}

def base_env(dbdir):
    env = dict(os.environ)
    env.update({
        'ADMIN_HTTP_PORT': str(PORT), 'ADMIN_HTTP_HOST': '127.0.0.1',
        'ADMIN_ADMIN_TOKEN': ADMIN, 'ADMIN_AGENT_TOKEN': AGENT,
        'ADMIN_JWT_SECRET': 'drill-jwt-secret',
        'ADMIN_DB_DIR': str(dbdir), 'ADMIN_DB_BACKUP_DIR': (DRILL / 'snapshots').as_posix(),
        'ADMIN_STORE_STRICT': '1', 'ADMIN_LOG_LEVEL': 'error',
        'NODE_TEST_CONTEXT': '', 'ADMIN_DB_FILE': '', 'ADMIN_DB_DISABLE': '',
    })
    return env

def start(dbdir, tag):
    fo = (DRILL / (tag + '.out.log')).open('w', encoding='utf-8')
    fe = (DRILL / (tag + '.err.log')).open('w', encoding='utf-8')
    p = subprocess.Popen(['node', 'src/server.js'], cwd=str(A), env=base_env(dbdir), stdout=fo, stderr=fe)
    PROCS.append((p, fo, fe))
    return p

def wait_health(p, timeout=25):
    t0 = time.time()
    while time.time() - t0 < timeout:
        if p.poll() is not None:
            return False
        s, b = http('GET', '/health', timeout=2)
        if s == 200 and b.get('ok') is True:
            return True
        time.sleep(0.3)
    return False

def stop(p):
    if p.poll() is None:
        p.terminate()
        try:
            p.wait(timeout=10)
        except subprocess.TimeoutExpired:
            p.kill()
            p.wait(timeout=5)
    time.sleep(0.6)

def stop_all():
    for p, fo, fe in PROCS:
        try:
            stop(p)
        except Exception:
            pass
        for f in (fo, fe):
            try:
                f.close()
            except Exception:
                pass

def main():
    if DRILL.exists():
        shutil.rmtree(DRILL)
    DRILL.mkdir(parents=True)
    dbdir = DRILL / 'data'
    ok('隔离目录重建', DRILL.exists() and not dbdir.exists())

    p = start(dbdir, 'boot1')
    ok('真实进程起服 /health 200', wait_health(p))
    s, st = http('GET', '/api/dev/status')
    ok('后端是真 SQLite（不是内存）', s == 200 and st.get('backend') == 'sqlite', st)
    ok('库文件落在隔离目录（非 :memory:）',
       s == 200 and 'standalone_root' in str(st.get('dbFile', '')) and ':memory:' not in str(st.get('dbFile', '')),
       st.get('dbFile'))
    s, r = http('POST', '/api/schools', {'id': 'drill-school', 'name': '演练校'})
    ok('建租户', s == 200 and r.get('ok') is True, r)
    s, r = http('POST', '/api/classes', {'schoolId': 'drill-school', 'class_id': 'drill-01', 'name': '演练班'})
    ok('建班级', s == 200 and r.get('ok') is True, r)
    s, r = http('POST', '/api/devices', {'schoolId': 'drill-school', 'class_id': 'drill-01', 'id': 'drill-dev-1', 'name': '演练设备'})
    ok('写业务行', s == 200 and r.get('ok') is True, r)
    s, bk0 = http('POST', '/api/dev/backup', {})
    default_path = str(bk0.get('backup', {}).get('path', ''))
    ok('默认备份目录读 ADMIN_DB_BACKUP_DIR（不靠调用方传 dir）',
       s == 200 and 'snapshots' in default_path and default_path.endswith('.db'), default_path)
    s, bk = http('POST', '/api/dev/backup', {'dir': (DRILL / 'snapshots').as_posix()})
    snap_size = bk.get('backup', {}).get('sizeBytes', 0)
    ok('热备份出一致快照', s == 200 and snap_size > 0, bk)
    snap = pathlib.Path(bk.get('backup', {}).get('path', ''))
    ok('快照文件真实存在', snap.exists() and snap.stat().st_size > 0)
    stop(p)

    # 反向：换个库目录重启，数据必须不在 —— 证明「重启不丢」不是恒真断言
    p2 = start(DRILL / 'other', 'other')
    ok('异库实例可起', wait_health(p2))
    s, r = http('GET', '/api/devices?schoolId=drill-school')
    devs = r.get('devices', [])
    ok('异库实例看不到演练设备（反向）',
       s == 200 and not any(d.get('id') == 'drill-dev-1' for d in devs), devs)
    stop(p2)

    # 同库重启：数据在
    p3 = start(dbdir, 'boot2')
    ok('同库重启起服', wait_health(p3))
    s, r = http('GET', '/api/devices?schoolId=drill-school')
    ok('重启不丢（设备仍在）',
       s == 200 and any(d.get('id') == 'drill-dev-1' for d in r.get('devices', [])), r)
    s, h = http('GET', '/api/dev/health')
    ok('库健康 integrity ok', s == 200 and h.get('health', {}).get('integrity') == 'ok', h)
    stop(p3)

    # 删库 → 用快照恢复 → 重启回读
    for n in ['admin.db', 'admin.db-wal', 'admin.db-shm']:
        q = dbdir / n
        if q.exists():
            q.unlink()
    ok('业务库已删', not (dbdir / 'admin.db').exists())
    shutil.copyfile(snap, dbdir / 'admin.db')
    ok('快照已放回', (dbdir / 'admin.db').exists() and (dbdir / 'admin.db').stat().st_size == snap.stat().st_size)
    p4 = start(dbdir, 'boot3')
    ok('恢复后起服', wait_health(p4))
    s, r = http('GET', '/api/devices?schoolId=drill-school')
    ok('删库恢复后设备仍在',
       s == 200 and any(d.get('id') == 'drill-dev-1' for d in r.get('devices', [])), r)
    s, h = http('GET', '/api/dev/health')
    ok('恢复后库健康', s == 200 and h.get('health', {}).get('integrity') == 'ok', h)
    stop(p4)
    return 1 if FAIL else 0

RC = 1
try:
    RC = main()
finally:
    stop_all()
print('[drill] 结果：' + str(PASS) + ' 通过 / ' + str(FAIL) + ' 失败')
sys.exit(RC)
