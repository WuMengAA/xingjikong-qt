#!/usr/bin/env node
/**
 * 星集控版本号 —— 解析与比较（**唯一实现**，被控端 C++ 侧同语义见
 * Stelarith-control-qt/src/main.cpp 的 compareVersion()）。
 *
 * 命名标准（2026-10-07 起同 DeepSeek Harness `@deepseek-ai/dsh`）：
 *     正式   X.Y.Z            0.6.23
 *     候选   X.Y.Z-rc.N       0.6.23-rc.1（N 从 1 起，同核心递增、换核心归零、转正即剥离）
 *     内测   X.Y.Z-alpha.N    0.6.23-alpha.1（更早的阶段，alpha < rc < 正式）
 *   成熟度标记（内测/公测/强制升级）不进版本号，归 ota.json 的 mandatory / notes 管。
 *   完整规则见 docs/版本号命名规范-2026-10-07.md。
 *
 * ⚠️ "alpha" / "rc" 是**两个并存的阶段后缀**，不是同一条链的两种叫法
 *    （dsh 真实例：0.1.2-alpha.5 → 0.1.2-rc.1 → 0.1.2；0.2.1-alpha.1、0.2.0-rc.2 并存）。
 *    号从 1 起、允许跳号（dsh 有 rc.1 → rc.2 → rc.5 这种）。
 *
 * 2026-12-03 追加「渠道」后缀（用户点单：日常用 dev、生产用 release、定期把 dev 晋成 release）：
 *     开发   X.Y.Z-dev        0.6.96-dev     日常自用/自测，可频繁出
 *     发行   X.Y.Z-release    0.6.96-release 生产只认这个，定期从同号 dev 晋升
 *   渠道后缀**不带编号**（同号只有一个 dev、一个 release），与 alpha.N / rc.N 的编号制无关。
 *
 * 比较语义（semver 子集，阶段权重由低到高）：
 *     核心三段 X.Y.Z 先比（缺段补 0）；
 *     核心打平后按权重：dev(0) < alpha.N(1) < rc.N(2) < 裸号(3) < release(4)；
 *     同核心同阶段比 N（rc.2 > rc.1、alpha.3 > alpha.1）；无编号阶段（dev/release）不比 N。
 *
 * ⚠️ release(4) 故意排在「裸号(3)」之上：裸号是 0.6.95 之前的遗留形态，
 *    不让「release 退回裸号」被判成等价（等价会掩盖一次降级）。
 *    非本标准的老后缀（"0.4.0-v1"、"-beta"）当空气 —— 历史数据里出现过，保持兼容。
 *
 * ⚠️ 三处实现必须同步：本文件（JS）、`Stelarith-control-qt/src/ota/ota_update.cpp`（OTA 判新旧）、
 *    `Stelarith-control-qt/src/plugin/plugin_market_filter.h`（插件兼容）。靠
 *    scripts/test-version-naming.mjs 的断言对齐；改任何一份先跑它。
 */

/** 阶段名 → 排序权重：数字越大越"更后"。裸号夹在 rc 与 release 之间（见文件头）。 */
const STAGE_RANK = { dev: 0, alpha: 1, rc: 2, '': 3, release: 4 };

/** 带编号的合法后缀：`alpha.N` / `rc.N`，N >= 1（**只吃阶段名本体**，不含前导 '-' ——
 *  调用处已经把 '-' 剥掉了）。 */
const STAGE_RE = /^(alpha|rc)\.([1-9]\d*)$/;

/** 不带编号的合法后缀：`dev` / `release`。 */
const PLAIN_STAGE_RE = /^(dev|release)$/;

/**
 * 把版本串拆成 { core, stage, n }：
 *   core   = "X.Y.Z" 核心三段（后缀已剥掉）
 *   stage  = "" / "alpha" / "rc" / "dev" / "release"
 *   n      = 阶段号；无编号后缀（含 dev/release）与老后缀时是 -1
 */
export function parseVersion(s) {
	const t = String(s).trim();
	const dash = t.indexOf('-');
	const core = dash > 0 ? t.slice(0, dash) : t;
	const stage = dash > 0 ? t.slice(dash + 1) : '';
	const m = STAGE_RE.exec(stage);
	if (m) return { core, stage: m[1], n: parseInt(m[2], 10) };
	if (PLAIN_STAGE_RE.test(stage)) return { core, stage, n: -1 };
	return { core, stage: '', n: -1 };   // 非法/老后缀当空气
}

/** 取核心三段里的第 i 段数字（缺段/非数字都当 0）。 */
function seg(core, i) {
	const v = parseInt(core.split('.')[i], 10);
	return Number.isFinite(v) ? v : 0;
}

/** 比两个版本号：a>b → 1，a<b → -1，相等 → 0。 */
export function cmpVersion(a, b) {
	const pa = parseVersion(a), pb = parseVersion(b);
	for (let i = 0; i < 4; i++) {   // 四段核心 X.Y.Z.W：缺段补 0，三段与四段可互比
		const d = seg(pa.core, i) - seg(pb.core, i);
		if (d) return d > 0 ? 1 : -1;
	}
	// 核心打平：先比阶段（alpha < rc < 正式），阶段相同才比号。
	const ra = STAGE_RANK[pa.stage] ?? -1, rb = STAGE_RANK[pb.stage] ?? -1;
	if (ra !== rb) return ra > rb ? 1 : -1;
	if (pa.n < 0 || pb.n < 0) return 0;
	return pa.n === pb.n ? 0 : (pa.n > pb.n ? 1 : -1);
}

/**
 * 是不是"预发布/开发中"版本（alpha.N / rc.N，或渠道后缀 dev / release）。
 * 用来给 CI / 自检挡住 "0.6.23-rc"、"0.6.23-rc.0"、"0.6.23-alpha"、"0.6.23-Beta.1"。
 */
export function isCandidate(v) {
	return /^\d+\.\d+\.\d+(?:\.\d+)?-(alpha|rc)\.[1-9]\d*$/.test(String(v).trim());
}

/** 开发渠道（日常自用/自测）。 */
export function isDev(v) {
	return /^\d+\.\d+\.\d+(?:\.\d+)?-dev$/.test(String(v).trim());
}

/** 发行渠道（生产只认这个）。 */
export function isRelease(v) {
	return /^\d+\.\d+\.\d+(?:\.\d+)?-release$/.test(String(v).trim());
}

/** 老式"裸号"（0.6.95 那代），新体系不再新增，只用于识别历史遗留。 */
export function isStable(v) {
	return /^\d+\.\d+\.\d+(?:\.\d+)?$/.test(String(v).trim());
}

/** 核心三段是否一致（用来判「同号晋升」）。 */
export function sameCore(a, b) {
	return parseVersion(a).core === parseVersion(b).core;
}
