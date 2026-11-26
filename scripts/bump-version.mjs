#!/usr/bin/env node
/**
 * 兼容入口（2026-11-26）：版本号逻辑已收口到 scripts/version.mjs。
 * 保留本文件名，旧的发版习惯 `node scripts/bump-version.mjs ...` 继续可用。
 */
import { main } from './version.mjs';

main(process.argv.slice(2));
