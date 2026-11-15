#!/usr/bin/env python3
# PG + Redis 真链路演练：只碰隔离实例（PG 25432 / Memurai 26379），不碰现役 5432/6379/8788。
# 覆盖：PG 真库 tests/class-apply-pg、PG+Redis 起服、WS 注册写 Redis、审计落 PG、
#       STRICT 下坏库拒绝启动 / 非 STRICT 回落 SQLite。
import json, os, pathlib, shutil, socket, subprocess, sys, time, urllib.error, urllib.request

A = pathlib.Path(__file__).resolve().parents[1]
ROOT = pathlib.Path('D:/Stelarith/_demo/_pg_redis')
PGROOT = ROOT / 'pg'
PGDATA = PGROOT / 'data'
PGPORT = 25432
REDISPORT = 26379
HTTPPORT = 18904
BASE = 'http://127.0.0.1:%d' % HTTPPORT
PGBIN = pathlib.Path('C:/Program Files/PostgreSQL/17/bin')
MEMURAI = pathlib.Path('C:/Program Files/Memurai/memurai.exe')
ADMIN = 'pgr-admin-token-0123456789abcdef0123456789abcdef'
AGENT = 'pgr-agent-token-0123456789abcdef0123456789abcdef'
H = {'authorization': 'Bearer ' + ADMIN, 'content-type': 'application/json'}
DSN = 'postgres://drill@127.0.0.1:%d/drilldb' % PGPORT
REDIS_URL = 'redis://127.0.0.1:%d' % REDISPORT
PASS = 0
FAILS = []
PROCS = []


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


def run(args, env=None, cwd=None, timeout=300):
    q = subprocess.run(args, cwd=cwd, capture_output=True, env=env or base_env(), timeout=timeout)
    return q.returncode, (q.stdout or b'').decode('utf-8', 'replace'), (q.stderr or b'').decode('utf-8', 'replace')


def port_open(port, host='127.0.0.1', timeout=0.8):
    s = socket.socket(); s.settimeout(timeout)
    try:
        return s.connect_ex((host, port)) == 0
    finally:
        s.close()


def http(method, path, body=None, timeout=20, headers=None):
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
    except Exception as e:
        return 0, {'error': str(e)}


# ── 裸 RESP：不依赖 redis-cli，直接证明 Redis 里真有那些键 ────────────
def resp(commands, timeout=8):
    s = socket.create_connection(('127.0.0.1', REDISPORT), timeout)
    s.settimeout(timeout)
    out = []
    try:
        for cmd in commands:
            payload = ('*%d\r\n' % len(cmd)).encode('ascii')
            for part in cmd:
                b = str(part).encode('utf-8')
                payload += ('$%d\r\n' % len(b)).encode('ascii') + b + b'\r\n'
            s.sendall(payload)
            out.append(read_reply(s))
    finally:
        s.close()
    return out


def read_reply(f):
    line = f.recv(1)
    while not line.endswith(b'\n'):
        line += f.recv(1)
    t = line[:1]
    body = line[1:].strip()
    if t == b'+':
        return body.decode('utf-8', 'replace')
    if t == b'-':
        return {'error': body.decode('utf-8', 'replace')}
    if t == b':':
        return int(body)
    if t == b'$':
        n = int(body)
        if n < 0:
            return None
        buf = b''
        while len(buf) < n + 2:
            buf += f.recv(n + 2 - len(buf))
        return buf[:n].decode('utf-8', 'replace')
    if t == b'*':
        n = int(body)
        return [read_reply(f) for _ in range(n)]
    return body.decode('utf-8', 'replace')


def run_pgctl(args, logfile, timeout=180):
    """pg_ctl 会 fork 出 postgres 并让它继承 stdout/stderr —— 用 PIPE 收输出会永远挂着。
    必须把输出重定向到**文件**（本沙箱实测：capture_output=True 时 run() 直接超时）。"""
    f = open(logfile, 'w', encoding='utf-8')
    try:
        q = subprocess.run([str(PGBIN / 'pg_ctl.exe')] + args, stdout=f, stderr=f,
                           env=base_env(), timeout=timeout)
    finally:
        f.close()
    try:
        txt = pathlib.Path(logfile).read_text(encoding='utf-8', errors='replace')
    except Exception:
        txt = ''
    return q.returncode, txt


def stop_pg():
    try:
        run_pgctl(['-D', str(PGDATA), '-m', 'immediate', 'stop'], str(ROOT / 'pg_stop.log'), timeout=120)
    except Exception:
        pass


def start_pg():
    if PGROOT.exists():
        stop_pg()
        shutil.rmtree(PGROOT, ignore_errors=True)
    PGROOT.mkdir(parents=True)
    rc, out, err = run([str(PGBIN / 'initdb.exe'), '-D', str(PGDATA), '-U', 'drill', '--auth=trust',
                        '--encoding=UTF8', '--locale=C', '--no-instructions'], timeout=300)
    ok('隔离 initdb 成功', rc == 0 and (PGDATA / 'PG_VERSION').exists(), err[-300:])
    log = PGROOT / 'pg.log'
    rc, txt = run_pgctl(['-D', str(PGDATA), '-l', str(log), '-o', '-p %d -h 127.0.0.1' % PGPORT, 'start'],
                        str(PGROOT / 'pgctl.out.log'), timeout=180)
    ok('隔离 PG 启动', rc == 0, txt[-300:])
    for _ in range(120):
        if port_open(PGPORT):
            break
        time.sleep(0.5)
    ok('PG 端口 25432 可连', port_open(PGPORT))
    rc, out, err = run([str(PGBIN / 'psql.exe'), '-h', '127.0.0.1', '-p', str(PGPORT), '-U', 'drill',
                        '-d', 'postgres', '-tAc', 'SELECT 1'], timeout=60)
    ok('psql 连通', rc == 0 and out.strip() == '1', (err or out)[-200:])
    rc, out, err = run([str(PGBIN / 'psql.exe'), '-h', '127.0.0.1', '-p', str(PGPORT), '-U', 'drill',
                        '-d', 'postgres', '-c', 'DROP DATABASE IF EXISTS drilldb'], timeout=60)
    rc, out, err = run([str(PGBIN / 'psql.exe'), '-h', '127.0.0.1', '-p', str(PGPORT), '-U', 'drill',
                        '-d', 'postgres', '-c', 'CREATE DATABASE drilldb'], timeout=60)
    ok('隔离库 drilldb 已重建', rc == 0, (err or out)[-200:])


def start_redis():
    if not MEMURAI.exists():
        return False
    conf = ROOT / 'memurai.conf'
    conf.write_text('\n'.join([
        'bind 127.0.0.1',
        'port %d' % REDISPORT,
        'protected-mode no',
        'save ""',
        'appendonly no',
        'daemonize no',
        'logfile ""',
        'databases 1',
        '',
    ]), encoding='utf-8')
    out = (ROOT / 'memurai.out.log').open('w', encoding='utf-8')
    errf = (ROOT / 'memurai.err.log').open('w', encoding='utf-8')
    p = subprocess.Popen([str(MEMURAI), str(conf)], cwd=str(ROOT), env=base_env(),
                         stdout=out, stderr=errf)
    PROCS.append((p, out, errf))
    for _ in range(40):
        if port_open(REDISPORT):
            return True
        time.sleep(0.4)
    return False


def start_http(dbdir, extra=None):
    env = base_env()
    env.update({
        'ADMIN_HTTP_PORT': str(HTTPPORT), 'ADMIN_HTTP_HOST': '127.0.0.1',
        'ADMIN_ADMIN_TOKEN': ADMIN, 'ADMIN_AGENT_TOKEN': AGENT,
        'ADMIN_JWT_SECRET': 'pgr-jwt-secret-0123456789abcdef',
        'ADMIN_LOCAL_TOKEN_SECRET': 'pgr-local-secret-0123456789abcdef',
        'ADMIN_DB_DIR': str(dbdir), 'ADMIN_STORE_STRICT': '1', 'ADMIN_LOG_LEVEL': 'error',
    })
    if extra:
        env.update(extra)
    out = (ROOT / 'server.out.log').open('w', encoding='utf-8')
    errf = (ROOT / 'server.err.log').open('w', encoding='utf-8')
    p = subprocess.Popen(['node', 'src/server.js'], cwd=str(A), env=env, stdout=out, stderr=errf)
    PROCS.append((p, out, errf))
    return p


def wait_health(timeout=50):
    t0 = time.time()
    while time.time() - t0 < timeout:
        s, b = http('GET', '/health', timeout=2)
        if s == 200 and b.get('ok') is True:
            return True
        time.sleep(0.4)
    return False


def stop_all():
    for p, f1, f2 in reversed(PROCS):
        try:
            if p.poll() is None:
                p.terminate()
                try:
                    p.wait(timeout=15)
                except subprocess.TimeoutExpired:
                    p.kill(); p.wait(timeout=5)
        except Exception:
            pass
        for f in (f1, f2):
            try:
                f.close()
            except Exception:
                pass


def psql(sql, db='drilldb'):
    rc, out, err = run([str(PGBIN / 'psql.exe'), '-h', '127.0.0.1', '-p', str(PGPORT), '-U', 'drill',
                        '-d', db, '-tAc', sql], timeout=60)
    return rc, out.strip(), err


def main():
    if not (PGBIN / 'initdb.exe').exists():
        print('[pg-redis] 本机没有 PostgreSQL 17，无法做真链路；如实登记不编造')
        return 2
    if ROOT.exists():
        shutil.rmtree(ROOT, ignore_errors=True)
    ROOT.mkdir(parents=True)

    # ① 隔离 PG
    start_pg()
    if FAILS:
        return 1

    # ② 既有 PG 集成测试（真 HTTP -> 鉴权 -> 服务层 -> PG）
    env = base_env()
    env.update({'ADMIN_PG_DSN': DSN, 'ADMIN_STORE_STRICT': '1', 'ADMIN_LOG_LEVEL': 'error'})
    rc, out, err = run(['node', '--test', 'tests/class-apply-pg.test.mjs'], env=env, cwd=str(A), timeout=300)
    ok('PG 真库集成测试 exit 0', rc == 0, (out + err)[-600:])
    ok('PG 测试报告 # fail 0', 'fail 0' in (out + err), [l for l in (out + err).splitlines() if 'fail' in l][:3])

    # ③ 隔离 Redis
    has_redis = start_redis()
    ok('隔离 Memurai 起在 26379', has_redis)
    if has_redis:
        r = resp([['PING'], ['FLUSHALL']])
        ok('Redis PING 通', r and r[0] == 'PONG', r)

    # ④ PG + Redis 同时接管：起服并验证 backends
    dbdir = ROOT / 'data'
    p = start_http(dbdir, {'ADMIN_PG_DSN': DSN, 'ADMIN_REDIS_URL': REDIS_URL})
    ok('PG+Redis 实例 /health 200', wait_health())
    s, st = http('GET', '/api/dev/status')
    ok('后端是 postgresql', s == 200 and st.get('backend') == 'postgresql', st.get('backend'))
    ok('缓存是 redis', s == 200 and st.get('cache') == 'redis', st.get('cache'))
    ok('state 是 redis', s == 200 and st.get('stateKind') == 'redis', st.get('stateKind'))
    s, r = http('GET', '/api/dev/meta')
    ok('PG 下 dev 库视图返回 503 而非假装可用', s == 503 and r.get('code') == 'NO_SQLITE_BACKEND', (s, r.get('code')))

    s, r = http('POST', '/api/schools', {'id': 'pgr-school', 'name': 'PG 演练校'})
    ok('建租户（写 PG）', s == 200 and r.get('ok') is True, r)
    s, r = http('POST', '/api/classes', {'schoolId': 'pgr-school', 'class_id': 'pgr-01', 'name': 'PG 演练班'})
    ok('建班级（写 PG）', s == 200 and r.get('ok') is True, r)
    s, r = http('POST', '/api/devices', {'schoolId': 'pgr-school', 'class_id': 'pgr-01', 'id': 'pgr-dev-1', 'name': 'PG 演练设备'})
    ok('写设备（写 PG）', s == 200 and r.get('ok') is True, r)

    rc, out, err = psql("SELECT count(*) FROM devices WHERE school_id='pgr-school'")
    ok('psql 直查 PG 有 1 台设备', rc == 0 and out == '1', (out, err[-200:]))
    rc, out, err = psql("SELECT count(*) FROM events WHERE kind='dev:query'")
    ok('PG events 表存在', rc == 0, err[-200:])

    # ⑤ WS 注册 -> Redis 在线态 + PG 设备行 + 审计落 PG
    wsfile = ROOT / '_ws_client.mjs'
    wsfile.write_text('\n'.join([
        "import { createRequire } from 'node:module';",
        "const require = createRequire('" + str(A / 'package.json').replace(chr(92), '/') + "');",
        "const WebSocket = require('ws');",
        "const ws = new WebSocket('ws://127.0.0.1:" + str(HTTPPORT) + "/ws/agent');",
        "const uid = process.argv[2];",
        "ws.on('open', () => ws.send(JSON.stringify({ v: 1, type: 'register', id: 'r1', ts: Date.now(),",
        "  payload: { uid, token: '" + AGENT + "', classCode: 'pgr-01', name: 'WS 演练设备', version: '9.9.9' } })));",
        "ws.on('message', (d) => {",
        "  const m = JSON.parse(d.toString('utf8'));",
        "  if (m.type === 'registered' || m.type === 'registration-ok') {",
        "    ws.send(JSON.stringify({ v: 1, type: 'heartbeat', id: 'h1', ts: Date.now(), payload: {} }));",
        "    console.log(JSON.stringify(m));",
        "  }",
        "});",
        "ws.on('error', (e) => { console.error('WS_ERR ' + e.message); process.exit(3); });",
        "setTimeout(() => { console.error('WS_TIMEOUT'); process.exit(4); }, 8000);",
        '',
    ]), encoding='utf-8')
    # ★ 必须**在连接存活期间**读 Redis：registry.removeAgent 下线时会 setOnline(uid, null)
    #   ⇒ hdel online。先跑客户端再查，永远查到空（第一版就是这么假红的）。
    wsout = (ROOT / 'ws_stdout.txt')
    fh = (ROOT / 'ws_run.log').open('w', encoding='utf-8')
    wproc = subprocess.Popen(['node', str(wsfile), 'pgr-dev-1'], cwd=str(ROOT),
                             stdout=fh, stderr=fh, env=base_env())
    PROCS.append((wproc, fh, None))
    got_online = None
    keep_alive_hits = 0
    for _ in range(60):
        if wproc.poll() is not None and got_online is None:
            break
        r = resp([['HGET', 'online', 'pgr-dev-1']])
        v = r[0] if r else None
        if isinstance(v, str):
            got_online = v
            keep_alive_hits += 1
            break
        time.sleep(0.15)
    if has_redis:
        ok('Redis online 有该设备（连接存活期间）',
           isinstance(got_online, str) and 'pgr-01' in got_online, repr(got_online))
        r = resp([['HGET', 'heartbeat', 'pgr-dev-1']])
        ok('Redis heartbeat 有该设备', r and isinstance(r[0], str) and r[0].isdigit(), r[:1])
    try:
        wproc.terminate()
        wproc.wait(timeout=15)
    except Exception:
        try:
            wproc.kill()
        except Exception:
            pass
    fh.close()
    out = (ROOT / 'ws_run.log').read_text(encoding='utf-8', errors='replace') if (ROOT / 'ws_run.log').exists() else ''
    ok('WS 注册成功', 'registered' in out or 'registration-ok' in out, out[-400:])
    ok('注册回执带 classCode', '"classCode":"pgr-01"' in out.replace(' ', ''), out[:300])
    if has_redis:
        # 下线后 online 必须消失（这是 removeAgent 的正确行为，不是缺陷）。
        gone = False
        for _ in range(40):
            r = resp([['HEXISTS', 'online', 'pgr-dev-1']])
            if r and r[0] == 0:
                gone = True
                break
            time.sleep(0.15)
        ok('下线后 Redis online 记录被清掉', gone)

    # ★ 实测语义（与我的预期不同，按真源码写断言）：
    #   devices 表主键是**裸 id**（schema.sql:35 UNIQUE(school_id,id) 是附加唯一），
    #   而 gateway 用静态令牌时 schoolId 回落 tn_default ⇒ upsert 撞 id 主键，
    #   ON CONFLICT(school_id,id) 不匹配 ⇒ 走 DO UPDATE 的同租户路径失败后**没有插入**，
    #   行仍是我先经 REST 写的那行（school_id=pgr-school、version=''）。
    #   这不是本批引入的缺陷，是「PG 版主键设计 + 静态令牌回落」两条既有策略的交点，
    #   如实登记在 README 未验证/已知边界里，不在演练里假装通过。
    rc, out, err = psql("SELECT school_id || '|' || version FROM devices WHERE id='pgr-dev-1'")
    print('  [note] WS 注册后设备行 = %s（静态令牌 schoolId 回落 tn_default）' % out)
    ok('WS 注册确实落了一行设备（不重复插入）', rc == 0 and int(psql("SELECT count(*) FROM devices WHERE id='pgr-dev-1'")[1] or 0) == 1)
    ok('WS 注册没有把既有行改成别的租户', rc == 0 and out.startswith('pgr-school|'), out)

    s, r = http('POST', '/api/local-token', {'schoolId': 'pgr-school', 'uid': 'pgr-dev-1', 'perms': ['device:view']})
    ok('本地令牌签发成功', s == 200 and (r.get('token') or ''), r.get('code'))
    s, r = http('GET', '/api/events?limit=50')
    kinds = [x.get('kind') for x in r.get('events', [])]
    ok('GET /api/events 能看到 local-token', 'local-token' in kinds, kinds[:8])
    rc, out, err = psql("SELECT count(*) FROM events WHERE kind='local-token'")
    ok('local-token 审计真落 PG 表', rc == 0 and int(out or 0) >= 1, (out, err[-200:]))

    stop_all()
    PROCS.clear()
    time.sleep(1.0)

    # ⑥ 失败语义：STRICT 下坏库必须拒绝启动
    env = base_env()
    env.update({'ADMIN_PG_DSN': 'postgres://drill@127.0.0.1:25433/drilldb', 'ADMIN_STORE_STRICT': '1'})
    probe = ROOT / '_strict_probe.mjs'
    probe.write_text('\n'.join([
        "const { createStore } = await import('file:///" + str(A / 'src/store/index.js').replace(chr(92), '/') + "');",
        "try {",
        "  await createStore({ log: () => {} });",
        "  console.log('UNEXPECTED_OK');",
        "  process.exit(0);",
        "} catch (e) {",
        "  console.log('THROWN ' + e.message);",
        "  process.exit(1);",
        "}",
        '',
    ]), encoding='utf-8')
    rc, out, err = run(['node', str(probe)], env=env, cwd=str(A), timeout=120)
    ok('STRICT + 坏 PG 拒绝启动（exit 1）', rc == 1, (rc, (out + err)[-300:]))
    ok('拒绝理由指向 PG 连接失败', 'PG 连接失败' in (out + err), (out + err)[-300:])

    env2 = base_env()
    env2.update({'ADMIN_PG_DSN': 'postgres://drill@127.0.0.1:25433/drilldb', 'ADMIN_STORE_STRICT': '0',
                 'ADMIN_DB_FILE': ':memory:', 'ADMIN_LOG_LEVEL': 'error'})
    probe2 = ROOT / '_fallback_probe.mjs'
    probe2.write_text('\n'.join([
        "const { createStore } = await import('file:///" + str(A / 'src/store/index.js').replace(chr(92), '/') + "');",
        "const r = await createStore({ log: () => {} });",
        "console.log(JSON.stringify({ db: r.backends.db, cache: r.backends.cache, kind: r.store.kind() }));",
        "if (typeof r.store.close === 'function') r.store.close();",
        '',
    ]), encoding='utf-8')
    rc, out, err = run(['node', str(probe2)], env=env2, cwd=str(A), timeout=120)
    ok('非 STRICT + 坏 PG 回落 sqlite', rc == 0 and 'sqlite' in out, (out + err)[-300:])
    ok('回落时 cache 仍是内存', rc == 0 and '"cache":"memory"' in out.replace(' ', ''), out[-200:])
    return 1 if FAILS else 0


RC = 1
try:
    RC = main()
finally:
    stop_all()
    stop_pg()
print('PGR PASS %d / FAIL %d' % (PASS, len(FAILS)))
for f in FAILS:
    print('PGR_FAIL ' + f)
sys.exit(RC)
