#!/usr/bin/env node
/**
 * 备份加密 + 异地副本 + 定时演练（用户 m30600 点单：备份加密/异地/定时）。
 *
 * 边界（诚实）：
 *   · 只做「加密 + 打包 + 投递接口 + 定时语义」，不注册任何生产计划任务
 *     （不写 Windows 计划任务 / 不写 PM2 cron / 不写 systemd timer）。
 *   · --remote-dir 是本地目录，--sink 是可插拔 ESM 模块，两者都只是「模拟异地」。
 *     真对象存储（S3/OSS）由学校自己写一个 sink 模块接进来，本文件不认识任何云厂商。
 *   · 密钥只从 env BACKUP_VAULT_KEY 或 --passphrase-file 读，绝不写死、绝不打印。
 *
 * 用法：
 *   node scripts/backup-vault.mjs --source <dir> --vault-dir <dir> [--remote-dir <dir>] [--sink <esm>]
 *   node scripts/backup-vault.mjs --decrypt --vault <file> --out <dir>
 *   node scripts/backup-vault.mjs --source <dir> --vault-dir <dir> --schedule --cycles 3 --interval-ms 200
 *
 * 为什么自带打包而不是 tar/zip：本机不保证有 tar/zip，且要让「加密前明文」可被断言校验。
 */
import { createHash, randomBytes, scryptSync, createCipheriv, createDecipheriv } from 'node:crypto';
import { readdirSync, readFileSync, writeFileSync, mkdirSync, statSync, existsSync, rmSync, unlinkSync } from 'node:fs';
import { join, basename, dirname, resolve, isAbsolute, relative, sep } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const MAGIC = 'STV1';
const SCRYPT_N = 16384;
const SCRYPT_R = 8;
const SCRYPT_P = 1;
const KEY_LEN = 32;

function die(msg, code) {
  console.error('[backup-vault] ' + msg);
  process.exit(code === undefined ? 2 : code);
}
function sha256(buf) { return createHash('sha256').update(buf).digest('hex'); }

function parseArgs(argv) {
  const o = { keep: 30, intervalMs: 1000, cycles: 1 };
  for (let i = 0; i < argv.length; i += 1) {
    const a = argv[i];
    const next = () => { i += 1; return argv[i]; };
    if (a === '--help' || a === '-h') o.help = true;
    else if (a === '--source') o.source = next();
    else if (a === '--vault-dir') o.vaultDir = next();
    else if (a === '--remote-dir') o.remoteDir = next();
    else if (a === '--sink') o.sink = next();
    else if (a === '--passphrase-file') o.passFile = next();
    else if (a === '--keep') o.keep = Number(next()) || 30;
    else if (a === '--once') o.once = true;
    else if (a === '--schedule') o.schedule = true;
    else if (a === '--interval-ms') o.intervalMs = Number(next()) || 1000;
    else if (a === '--cycles') o.cycles = Number(next()) || 1;
    else if (a === '--decrypt') o.decrypt = true;
    else if (a === '--vault') o.vault = next();
    else if (a === '--out') o.out = next();
    else die('未知参数：' + a);
  }
  return o;
}

/** 密钥来源：env 优先，其次 --passphrase-file。都没有就拒绝，不猜默认口令。 */
function readPassphrase(o) {
  const fromEnv = process.env.BACKUP_VAULT_KEY;
  if (typeof fromEnv === 'string' && fromEnv.length > 0) return fromEnv;
  if (o.passFile) {
    const p = isAbsolute(o.passFile) ? o.passFile : resolve(o.passFile);
    if (!existsSync(p)) die('口令文件不存在：' + p);
    const s = readFileSync(p, 'utf8').replace(/\r?\n$/g, '');
    if (!s) die('口令文件是空的：' + p);
    return s;
  }
  return die('缺口令：设 env BACKUP_VAULT_KEY 或传 --passphrase-file（不提供默认口令）');
}

/** 递归收集普通文件，按相对路径排序（顺序稳定，密文才可复现比对）。 */
function walk(root, base, acc) {
  for (const name of readdirSync(root).sort()) {
    const abs = join(root, name);
    const st = statSync(abs);
    if (st.isDirectory()) walk(abs, base, acc);
    else if (st.isFile()) acc.push({ abs, rel: relative(base, abs).split(sep).join('/') });
  }
  return acc;
}

/** 明文归档：MAGIC + uint32BE(manifest 长度) + manifest JSON + 各文件内容顺序拼接。 */
function packArchive(sourceDir) {
  const files = walk(sourceDir, sourceDir, []);
  if (!files.length) return { files: [], buf: null };
  const manifest = [];
  const chunks = [];
  for (const f of files) {
    const buf = readFileSync(f.abs);
    manifest.push({ name: f.rel, size: buf.length, sha256: sha256(buf) });
    chunks.push(buf);
  }
  const mbuf = Buffer.from(JSON.stringify(manifest), 'utf8');
  const head = Buffer.alloc(4);
  head.writeUInt32BE(mbuf.length, 0);
  return { files: manifest, buf: Buffer.concat([Buffer.from(MAGIC, 'ascii'), head, mbuf, ...chunks]) };
}

function unpackArchive(plain) {
  if (plain.length < 8) throw new Error('明文太短');
  if (plain.subarray(0, 4).toString('ascii') !== MAGIC) throw new Error('明文魔数不对');
  const mlen = plain.readUInt32BE(4);
  if (mlen <= 0 || 8 + mlen > plain.length) throw new Error('manifest 长度越界');
  const manifest = JSON.parse(plain.subarray(8, 8 + mlen).toString('utf8'));
  const out = [];
  let off = 8 + mlen;
  for (const m of manifest) {
    if (off + m.size > plain.length) throw new Error('文件内容截断：' + m.name);
    const buf = plain.subarray(off, off + m.size);
    off += m.size;
    if (sha256(buf) !== m.sha256) throw new Error('文件摘要不匹配：' + m.name);
    out.push({ name: m.name, buf });
  }
  return { manifest, out };
}

function encrypt(plain, passphrase) {
  const salt = randomBytes(16);
  const key = scryptSync(passphrase, salt, KEY_LEN, { N: SCRYPT_N, r: SCRYPT_R, p: SCRYPT_P });
  const iv = randomBytes(12);
  const c = createCipheriv('aes-256-gcm', key, iv);
  const body = Buffer.concat([c.update(plain), c.final()]);
  return { salt, iv, tag: c.getAuthTag(), body, plainSha256: sha256(plain) };
}

function decrypt(header, body, passphrase) {
  const salt = Buffer.from(header.salt, 'base64');
  const iv = Buffer.from(header.iv, 'base64');
  const tag = Buffer.from(header.tag, 'base64');
  const key = scryptSync(passphrase, salt, KEY_LEN, { N: SCRYPT_N, r: SCRYPT_R, p: SCRYPT_P });
  const d = createDecipheriv('aes-256-gcm', key, iv);
  d.setAuthTag(tag);
  const plain = Buffer.concat([d.update(body), d.final()]);
  // VAULT-REVERSE-ANCHOR: sha256 check
  if (sha256(plain) !== header.plainSha256) throw new Error('明文摘要与 header 不一致');
  return plain;
}

function stamp() { return new Date().toISOString().replace(/[:.]/g, '-'); }

function prune(dir, keep) {
  if (!dir || !existsSync(dir)) return 0;
  const all = readdirSync(dir).filter((n) => n.endsWith('.vault')).sort();
  const excess = all.slice(0, Math.max(0, all.length - keep));
  for (const n of excess) { try { unlinkSync(join(dir, n)); } catch (e) { /* 已不在 */ } }
  return excess.length;
}

/** 本地副本 sink：把 .vault 复制到 --remote-dir。 */
function deliverToDir(file, remoteDir) {
  if (!remoteDir) return null;
  mkdirSync(remoteDir, { recursive: true });
  const dest = join(remoteDir, basename(file));
  writeFileSync(dest, readFileSync(file));
  return dest;
}

/** 可插拔 sink：动态 import 模块，调用其 put({localPath,name})。 */
async function deliverToSink(file, sinkSpec) {
  if (!sinkSpec) return null;
  const url = sinkSpec.startsWith('.') || isAbsolute(sinkSpec) ? pathToFileURL(resolve(sinkSpec)).href : sinkSpec;
  const mod = await import(url);
  const fn = mod.put || (mod.default && mod.default.put);
  if (typeof fn !== 'function') throw new Error('sink 模块没有导出 put({localPath,name})：' + sinkSpec);
  const r = await fn({ localPath: file, name: basename(file) });
  return r === undefined ? true : r;
}

async function runOnce(o, passphrase) {
  const packed = packArchive(resolve(o.source));
  if (!packed.buf) return { skipped: true, reason: '源目录没有文件' };
  const enc = encrypt(packed.buf, passphrase);
  const header = {
    v: 1, alg: 'aes-256-gcm', kdf: 'scrypt', n: SCRYPT_N, r: SCRYPT_R, p: SCRYPT_P,
    salt: enc.salt.toString('base64'), iv: enc.iv.toString('base64'), tag: enc.tag.toString('base64'),
    plainSha256: enc.plainSha256, files: packed.files,
    createdAt: new Date().toISOString(), source: resolve(o.source),
  };
  mkdirSync(resolve(o.vaultDir), { recursive: true });
  const dest = join(resolve(o.vaultDir), 'vault-' + stamp() + '.vault');
  writeFileSync(dest, Buffer.concat([Buffer.from(JSON.stringify(header), 'utf8'), Buffer.from('\n', 'utf8'), enc.body]));
  const sent = [];
  const d1 = deliverToDir(dest, o.remoteDir);
  if (d1) sent.push(d1);
  const d2 = await deliverToSink(dest, o.sink);
  if (d2) sent.push(String(d2));
  const pruned = prune(o.vaultDir, o.keep) + prune(o.remoteDir, o.keep);
  return { dest, bytes: statSync(dest).size, files: packed.files.length, remote: sent, pruned };
}

function doDecrypt(o, passphrase) {
  const p = resolve(o.vault);
  if (!existsSync(p)) die('vault 文件不存在：' + p);
  const raw = readFileSync(p);
  const nl = raw.indexOf(0x0a);
  if (nl <= 0) die('vault 文件没有 header 行');
  let header;
  try { header = JSON.parse(raw.subarray(0, nl).toString('utf8')); }
  catch (e) { return die('header 不是合法 JSON：' + e.message); }
  if (header.v !== 1 || header.alg !== 'aes-256-gcm' || header.kdf !== 'scrypt')
    return die('vault 格式不支持：' + JSON.stringify({ v: header.v, alg: header.alg, kdf: header.kdf }));
  let plain;
  try { plain = decrypt(header, raw.subarray(nl + 1), passphrase); }
  catch (e) { return die('解密失败（口令错或文件被改）：' + e.message); }
  let un;
  try { un = unpackArchive(plain); }
  catch (e) { return die('归档解析失败：' + e.message); }
  const out = resolve(o.out || 'vault-out');
  mkdirSync(out, { recursive: true });
  for (const f of un.out) {
    const dest = join(out, f.name);
    mkdirSync(dirname(dest), { recursive: true });
    writeFileSync(dest, f.buf);
  }
  console.log('[backup-vault] 已解密 ' + un.out.length + ' 个文件 → ' + out);
  return { out, count: un.out.length };
}

function sleep(ms) { return new Promise((r) => setTimeout(r, ms)); }

async function main() {
  const o = parseArgs(process.argv.slice(2));
  if (o.help) {
    console.log('用法：node scripts/backup-vault.mjs --source <dir> --vault-dir <dir> [--remote-dir <dir>] [--sink <esm>] [--keep N] [--schedule --interval-ms N --cycles N] [--decrypt --vault <file> --out <dir>]');
    console.log('口令：env BACKUP_VAULT_KEY 或 --passphrase-file <file>。');
    return 0;
  }
  const passphrase = readPassphrase(o);
  if (o.decrypt) {
    if (!o.vault) return die('--decrypt 需要 --vault <file>');
    return doDecrypt(o, passphrase) === undefined ? 1 : 0;
  }
  if (!o.source) return die('需要 --source <dir>');
  if (!existsSync(resolve(o.source))) return die('源目录不存在：' + o.source);
  if (!o.vaultDir) return die('需要 --vault-dir <dir>');
  if (!o.schedule) {
    const r = await runOnce(o, passphrase);
    if (r.skipped) { console.log('[backup-vault] 跳过：' + r.reason); return 1; }
    console.log('[backup-vault] ' + basename(r.dest) + '  ' + (r.bytes / 1024).toFixed(1) + ' KB  ' + r.files + ' 个文件'
      + '  副本=' + (r.remote.length || 0) + '  清理=' + r.pruned);
    return 0;
  }
  for (let i = 0; i < o.cycles; i += 1) {
    const r = await runOnce(o, passphrase);
    if (r.skipped) { console.log('[backup-vault] 周期 ' + (i + 1) + ' 跳过：' + r.reason); return 1; }
    console.log('[backup-vault] 周期 ' + (i + 1) + '/' + o.cycles + ' → ' + basename(r.dest) + '  副本=' + (r.remote.length || 0) + '  清理=' + r.pruned);
    if (i + 1 < o.cycles) await sleep(o.intervalMs);
  }
  return 0;
}

main().then((code) => { process.exit(code || 0); }).catch((e) => die('未捕获异常：' + (e && e.stack ? e.stack : e), 1));
