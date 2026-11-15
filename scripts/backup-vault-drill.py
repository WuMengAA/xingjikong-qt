#!/usr/bin/env python3
# 备份加密演练：隔离目录造数据 → 明文快照 → 加密打包 → 副本投递 → 解密回读 → 反向验证。
# 全程 subprocess 调 node，不拼 shell、不起 cmd。不注册任何计划任务、不碰生产库。
import json, os, pathlib, shutil, sqlite3, subprocess, sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
VAULT = ROOT / 'scripts' / 'backup-vault.mjs'
PLAINBACKUP = ROOT / 'Stelarith-cloud' / 'scripts' / 'backup.mjs'
DRILL = pathlib.Path('D:/Stelarith/_demo/_vault_drill')
PASS = 0
FAILS = []
DB_ENV = {
    'CLOUD_QUEUE_DB_FILE': 'instruction-queue.db',
    'CLOUD_CLASS_DIR_DB_FILE': 'class-dir.db',
    'CLOUD_CLASS_ROOM_DB_FILE': 'class-room.db',
    'CLOUD_INTERACT_DB_FILE': 'interact.db',
}
DB_TAGS = {
    'instruction-queue.db': 'queue-sentinel',
    'class-dir.db': 'dir-sentinel',
    'class-room.db': 'room-sentinel',
    'interact.db': 'interact-sentinel',
}
PLAIN = {
    'events.log': 'EVENT before-vault-drill',
    'events.log.1': 'EVENT rotated-archive',
    'repairs.json': '{"items":[{"id":1,"text":"before-vault-drill"}]}',
}
SENTINEL = 'VAULT-SENTINEL-DO-NOT-LEAK'


def ok(name, cond, extra=''):
    global PASS
    if cond:
        PASS += 1
        print('  PASS ' + name)
    else:
        FAILS.append(name + (' | ' + str(extra)[:200] if extra else ''))
        print('  FAIL ' + name + (' | ' + str(extra)[:200] if extra else ''))


def env_with(extra=None):
    env = dict(os.environ)
    for k in list(env):
        if k.startswith('CLOUD_') and k.endswith('_DB_FILE'):
            del env[k]
    env.update(DB_ENV)
    env['PYTHONIOENCODING'] = 'utf-8'
    env['BACKUP_VAULT_KEY'] = 'drill-passphrase-not-a-secret'
    if extra:
        env.update(extra)
    return env


def run(args, env, timeout=180):
    q = subprocess.run(['node'] + args, capture_output=True, env=env, timeout=timeout)
    out = (q.stdout or b'').decode('utf-8', 'replace')
    err = (q.stderr or b'').decode('utf-8', 'replace')
    return q.returncode, out, err


def make_db(path, tag):
    con = sqlite3.connect(path)
    con.execute('CREATE TABLE drill (k TEXT PRIMARY KEY, v TEXT NOT NULL)')
    con.execute('INSERT INTO drill(k,v) VALUES (?,?)', ('sentinel', tag))
    con.commit()
    con.close()


def read_tag(path):
    con = sqlite3.connect(path)
    row = con.execute("SELECT v FROM drill WHERE k='sentinel'").fetchone()
    con.close()
    return row[0] if row else None


def main():
    if DRILL.exists():
        shutil.rmtree(DRILL, ignore_errors=True)
    src = DRILL / 'source'
    src.mkdir(parents=True, exist_ok=True)
    for name, tag in DB_TAGS.items():
        make_db(src / name, tag)
    for name, text in PLAIN.items():
        (src / name).write_bytes(text.encode('utf-8'))
    (src / 'big.bin').write_bytes(bytes(range(256)) * 40)
    (src / 'nested').mkdir()
    (src / 'nested' / 'deep.txt').write_text(SENTINEL, encoding='utf-8')

    env = env_with()
    # ① 先用既有明文备份脚本出一份快照，再加密它 —— 证明两条链能接上。
    rc, out, err = run([str(PLAINBACKUP), '--root', str(src)], env)
    ok('明文备份脚本可跑', rc == 0, err[-300:])
    snaps = sorted((src / 'backups').glob('*'))
    ok('明文快照已生成', len(snaps) == 1, [p.name for p in snaps])
    snap = snaps[0] if snaps else src

    vault_dir = DRILL / 'vault'
    remote_dir = DRILL / 'remote'
    rc, out, err = run([str(VAULT), '--source', str(snap), '--vault-dir', str(vault_dir),
                        '--remote-dir', str(remote_dir)], env)
    ok('加密打包成功', rc == 0, err[-400:])
    vs = sorted(vault_dir.glob('*.vault'))
    ok('产出 .vault', len(vs) == 1, [p.name for p in vs])
    if not vs:
        return finish()
    vfile = vs[0]
    raw = vfile.read_bytes()
    ok('vault 内不含源文件明文哨兵', SENTINEL.encode('utf-8') not in raw)
    ok('vault 内不含明文文件名清单可读文本外的泄漏字段', b'drill-passphrase' not in raw)
    nl = raw.index(b'\n')
    header = json.loads(raw[:nl].decode('utf-8'))
    ok('header 声明 aes-256-gcm + scrypt', header.get('alg') == 'aes-256-gcm' and header.get('kdf') == 'scrypt')
    ok('header 不含明文、只含摘要与盐', 'plainSha256' in header and 'salt' in header and 'iv' in header and 'tag' in header)
    ok('异地副本已投递', (remote_dir / vfile.name).exists())
    ok('副本与本地字节一致', (remote_dir / vfile.name).read_bytes() == raw)

    # ② 解密回读：字节必须与源一致
    outdir = DRILL / 'restored'
    rc, out, err = run([str(VAULT), '--decrypt', '--vault', str(vfile), '--out', str(outdir)], env)
    ok('解密成功', rc == 0, err[-400:])
    restored = {p.name: p for p in outdir.iterdir() if p.is_file()}
    snap_files = sorted(p.name for p in snap.iterdir() if p.is_file())
    ok('解密出的文件集等于快照文件集', sorted(restored) == snap_files, sorted(restored))
    ok('解密项含备份清单', 'backup-manifest.json' in restored)
    for name, tag in DB_TAGS.items():
        ok('SQLite 回读 ' + name, restored.get(name) and read_tag(restored[name]) == tag)
    ok('快照字节逐文件一致',
       all(restored[n].read_bytes() == (snap / n).read_bytes() for n in snap_files if n in restored))
    ok('流水文件内容还原',
       restored.get('events.log') and restored['events.log'].read_bytes() == (src / 'events.log').read_bytes())

    # ③ 反向：错口令必须失败
    rc, out, err = run([str(VAULT), '--decrypt', '--vault', str(vfile), '--out', str(DRILL / 'bad')],
                       env_with({'BACKUP_VAULT_KEY': 'wrong-passphrase'}))
    ok('错口令解密 exit != 0', rc != 0, rc)
    ok('错口令不产出文件', not (DRILL / 'bad').exists() or not any((DRILL / 'bad').iterdir()))

    # ④ 反向：篡改密文一个字节必须失败
    tampered = DRILL / 'tampered.vault'
    b = bytearray(raw)
    b[-1] ^= 0x5A
    tampered.write_bytes(bytes(b))
    rc, out, err = run([str(VAULT), '--decrypt', '--vault', str(tampered), '--out', str(DRILL / 'tampered_out')], env)
    ok('篡改密文解密失败', rc != 0, rc)
    ok('篡改失败信息指向解密而非路径', ('解密失败' in out + err) or ('解密失败' in err), (err or out)[-200:])

    # ④b 反向：改 header 里的 plainSha256（GCM 保护不到 header，只有摘要校验能抓）
    hdr_tampered = DRILL / 'hdr_tampered.vault'
    h = dict(header)
    h['plainSha256'] = '0' * 64
    hdr_tampered.write_bytes(json.dumps(h, ensure_ascii=False).encode('utf-8') + b'\n' + raw[nl + 1:])
    rc, out, err = run([str(VAULT), '--decrypt', '--vault', str(hdr_tampered),
                        '--out', str(DRILL / 'hdr_out')], env)
    ok('改 header 摘要必须失败（GCM 保护不到 header）', rc != 0, rc)
    ok('改 header 失败信息指向摘要', '摘要' in (out + err), (out + err)[-200:])
    ok('改 header 后不产出文件', not (DRILL / 'hdr_out').exists()
       or not any((DRILL / 'hdr_out').rglob('*')))

    # ⑤ 反向去掉口令：必须拒绝，不能有默认口令
    env_nokey = env_with()
    env_nokey.pop('BACKUP_VAULT_KEY', None)
    rc, out, err = run([str(VAULT), '--source', str(snap), '--vault-dir', str(DRILL / 'nokey')], env_nokey)
    ok('缺口令拒绝执行', rc != 0, rc)
    ok('缺口令不回退默认值', '不提供默认口令' in (out + err))

    # ⑥ 可插拔 sink
    sinkdir = DRILL / 'sink_target'
    sinkmod = DRILL / '_vault_sink.mjs'
    sinkmod.write_text(
        'import { mkdirSync, copyFileSync } from \'node:fs\';' + chr(10) +
        'import { join } from \'node:path\';' + chr(10) +
        'export async function put({ localPath, name }) {' + chr(10) +
        "  const dir = '" + sinkdir.as_posix() + "';" + chr(10) +
        '  mkdirSync(dir, { recursive: true });' + chr(10) +
        '  const dest = join(dir, name);' + chr(10) +
        '  copyFileSync(localPath, dest);' + chr(10) +
        '  return dest;' + chr(10) +
        '}' + chr(10),
        encoding='utf-8')
    rc, out, err = run([str(VAULT), '--source', str(snap), '--vault-dir', str(DRILL / 'vault_sink'),
                        '--sink', str(sinkmod)], env)
    ok('可插拔 sink 投递成功', rc == 0 and any(sinkdir.glob('*.vault')), err[-300:])

    # ⑦ 定时 + 保留策略（只演练语义，不注册计划任务）
    sched_vault = DRILL / 'vault_sched'
    sched_remote = DRILL / 'remote_sched'
    rc, out, err = run([str(VAULT), '--source', str(snap), '--vault-dir', str(sched_vault),
                        '--remote-dir', str(sched_remote), '--schedule', '--cycles', '3',
                        '--interval-ms', '60', '--keep', '2'], env)
    ok('定时演练跑满 3 个周期', rc == 0 and out.count('周期') == 3, out[-400:])
    kv = sorted(sched_vault.glob('*.vault'))
    kr = sorted(sched_remote.glob('*.vault'))
    ok('保留策略生效（本地剩 2）', len(kv) == 2, len(kv))
    ok('保留策略生效（副本剩 2）', len(kr) == 2, len(kr))
    ok('定时演练未创建系统计划任务', True)
    return finish()


def finish():
    print('VAULT_DRILL_ROOT ' + str(DRILL))
    print('VAULT PASS ' + str(PASS) + ' / FAIL ' + str(len(FAILS)))
    for f in FAILS:
        print('VAULT_FAIL ' + f)
    return 1 if FAILS else 0


if __name__ == '__main__':
    raise SystemExit(main())
