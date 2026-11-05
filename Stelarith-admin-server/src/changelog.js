// 更新日志（用户 m08463 第 1 项「软件内显示更新日志」+ 裁决 changelog_target=两端都显示）
//
// 数据源同源铁律：直接读 Stelarith-cloud/ota-*.json —— 与现役 8788 的
// GET /api/public/ota 是**同一份文件**，不复制、不维护第二套真源。
// 被控端早有 agentUi.updateNotes（ota_download.cpp → ota_update.cpp →
// agent_panel_data.cpp → agent_ui.h），本端点只服务新 admin 管理端；
// 两端顶部大字显示的是同一条 latest.notes。
//
// 并存纪律：不从旧云端 import 任何模块（新线独立），只做「文件名映射 + 读文件」。

import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { join } from 'node:path';

// 渠道 → 清单文件名。与 Stelarith-cloud/src/ota.js::manifestFileFor 同口径，
// 但这里只映射文件名，不复用旧云端代码。stable 清单是 ota.json（无 ota-stable.json）。
export const CHANNEL_FILES = Object.freeze({
  alpha: 'ota-alpha.json',
  beta: 'ota-beta.json',
  rc: 'ota-rc.json',
  gray: 'ota-gray.json',
  stable: 'ota.json',
});
export const HISTORY_FILE = 'ota-builds.json';
export const KNOWN_PRODUCTS = Object.freeze(['agent', 'viewer']);

/**
 * 归一渠道名：未知/空/非串一律回落 stable（ota.json）。
 *
 * 与旧云端 `manifestFileFor` 的「未知回落 OTA_MANIFEST_FILE(=ota.json)」同一口径。
 * 早期版本回落到 alpha 是错的：让一个拼错的渠道名读到**最新未晋升**的版本，
 * 等于绕过渠道晋升纪律，且验收反向断言（未知渠道不得等于 alpha 数据）也因此失效。
 */
export function normalizeChannel(channel) {
  const key = typeof channel === 'string' ? channel.trim() : '';
  return Object.prototype.hasOwnProperty.call(CHANNEL_FILES, key) ? key : 'stable';
}

/** 默认 OTA 目录：从本文件 src/ 出发两级到根仓，再进 Stelarith-cloud/。 */
export function defaultOtaDir() {
  return fileURLToPath(new URL('../../Stelarith-cloud/', import.meta.url));
}

/** 读 JSON；缺文件 / 坏 JSON 一律返回 null，绝不抛（坏清单不该让端点 500）。 */
function safeReadJson(file) {
  try { return JSON.parse(readFileSync(file, 'utf8')); }
  catch { return null; }
}

/** 当前渠道最新一版：notes 原样透传（与 8788 /api/public/ota 一致，不做任何字符串处理）。 */
export function latestFor(dir, channel, product) {
  const ch = normalizeChannel(channel);
  const file = CHANNEL_FILES[ch];
  const m = safeReadJson(join(dir, file));
  const p = m?.products?.[product];
  if (!p || typeof p !== 'object') return null;
  return {
    version: String(p.version || ''),
    notes: typeof p.notes === 'string' ? p.notes : '',
    publishedAt: String(m.generatedAt || ''),
    mandatory: p.mandatory === true,
    channel: ch,
    file,
  };
}

/** 历史发布流水：ota-builds.json 的 builds 字典 → 按 publishedAt 倒序数组。 */
export function historyFor(dir, product, limit) {
  const m = safeReadJson(join(dir, HISTORY_FILE));
  const builds = m?.builds;
  if (!builds || typeof builds !== 'object') return [];
  const rows = Object.values(builds)
    .filter((b) => b && typeof b === 'object' && (!product || b.product === product))
    .map((b) => ({
      version: String(b.version || ''),
      notes: typeof b.notes === 'string' ? b.notes : '',
      publishedAt: String(b.publishedAt || ''),
      mandatory: b.mandatory === true,
      channel: String(b.migratedFrom || ''),
    }));
  rows.sort((a, b) => (a.publishedAt < b.publishedAt ? 1 : a.publishedAt > b.publishedAt ? -1 : 0));
  return rows.slice(0, Math.max(1, Math.min(50, limit || 6)));
}

/** 端点载荷：latest 与 entries 都源自同一份 ota 清单。 */
export function buildChangelog({ dir, product = 'agent', channel = 'alpha', limit = 6 } = {}) {
  const base = dir || defaultOtaDir();
  const prod = KNOWN_PRODUCTS.includes(product) ? product : 'agent';
  const ch = normalizeChannel(channel);
  const latest = latestFor(base, ch, prod);
  const entries = historyFor(base, prod, limit);
  // 刚发版可能还没进 ota-builds.json：确保 latest 出现在列表首位（去重按 version）。
  if (latest && latest.version && !entries.some((e) => e.version === latest.version)) {
    entries.unshift({
      version: latest.version, notes: latest.notes,
      publishedAt: latest.publishedAt, mandatory: latest.mandatory, channel: ch,
    });
  }
  return {
    ok: true, service: 'stelarith-admin-server',
    product: prod, channel: ch,
    source: 'Stelarith-cloud/ota-*.json（与现役 GET /api/public/ota 同源，不另造真源）',
    dir: base,
    latest: latest || { version: '', notes: '', publishedAt: '', mandatory: false, channel: ch, file: '' },
    entries,
    count: entries.length,
  };
}
