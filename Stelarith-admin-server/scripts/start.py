# 独立部署启动器：读 .env 注入环境，再起 node src/server.js。
# 为什么需要它：config.js 在模块评估期直接读 process.env，服务本身不加载 .env；
#   .env.example 让用户「复制为 .env 填值」，若没有这层，填了也不生效。
# 全程 Python（用户 m30311「不用cmd，用python」），不依赖 dotenv 等第三方包。
# 规则：已存在的进程环境变量优先（宿主 / 密钥库注入赢），.env 只补缺。
import os, sys, pathlib, subprocess

A = pathlib.Path(__file__).resolve().parents[1]
REQUIRED = ['ADMIN_AGENT_TOKEN', 'ADMIN_ADMIN_TOKEN', 'ADMIN_JWT_SECRET', 'ADMIN_LOCAL_TOKEN_SECRET']

def load_env(p):
    out = {}
    if not p.exists():
        return out
    for line in p.read_text(encoding='utf-8-sig', errors='replace').splitlines():
        s = line.strip()
        if not s or s.startswith('#') or '=' not in s:
            continue
        k, v = s.split('=', 1)
        k, v = k.strip(), v.strip()
        if len(v) >= 2 and v[0] == v[-1] and v[0] in ('"', "'"):
            v = v[1:-1]
        if k:
            out[k] = v
    return out

env = dict(os.environ)
file_vals = load_env(A / '.env')
for k, v in file_vals.items():
    if not env.get(k):
        env[k] = v
strict = '--strict' in sys.argv or env.get('ADMIN_STORE_STRICT', '') in ('1', 'true', 'yes')
check = '--check' in sys.argv
if strict:
    missing = [k for k in REQUIRED if not env.get(k) or str(env[k]).startswith('dev-')]
    if missing:
        print('[start] 拒绝启动：以下生产必填项缺失或仍是 dev 默认值：' + ', '.join(missing))
        sys.exit(2)
if check:
    print('[start] 就绪检查通过：.env 键=' + str(len(file_vals))
          + '；strict=' + str(strict)
          + '；JWT_SECRET=' + ('已设' if env.get('ADMIN_JWT_SECRET') else '未设'))
    sys.exit(0)
print('[start] 已注入 ' + str(len(file_vals)) + ' 个 .env 键；起 node src/server.js')
p = subprocess.Popen(['node', 'src/server.js'], cwd=str(A), env=env)
try:
    sys.exit(p.wait())
except KeyboardInterrupt:
    p.terminate()
    try:
        p.wait(timeout=10)
    except subprocess.TimeoutExpired:
        p.kill()
    sys.exit(130)
