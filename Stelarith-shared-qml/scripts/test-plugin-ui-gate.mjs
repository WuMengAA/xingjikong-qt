#!/usr/bin/env node
// 星集控 · 插件声明式 UI（外挂 UI）· 源码契约门禁
// ─────────────────────────────────────────────────────────────────────────────
// 为什么需要：这条能力的约束是**跨语言、跨文件**的——
//   白名单/规模常量在 plugin_ui.h，拍平逻辑在 plugin_ui.cpp，
//   事件回传在 plugin_ui_store.cpp → pluginhost_api_ext.cpp，
//   QML 拿到的模型 role 在 plugin_ui.cpp::roleNames()，
//   渲染器在 qml/shell/pages/PluginUiRow.qml（十种 kind），
//   入口在 AgentPages.js + agent_ui.h 的 setContextProperty。
// 任何一处漏改，故障都是**静默**的：
//   · role 改名而 QML 没跟 ⇒ 整页空行（不报错，只是什么都不显示）
//   · uiEvent 没 connect ⇒ 按钮能点、插件永远收不到（同 2026-11-05 修的那个 bug）
//   · kind 加了但渲染器没加 ⇒ 那类节点被静默吞掉
// 所以这里用 grep 源码把这几处钉死。与既有 .mjs 门禁同一范式
// （test-plugin-island-gate / test-island-forms），独立脚本、不进构建。
//
// 用法：cd Stelarith-xingjikong-qt && node Stelarith-shared-qml/scripts/test-plugin-ui-gate.mjs
// 退出码：0 全过；1 有失败。
// ⚠️ 匹配前先剥注释 —— 本门禁的断言文案本身就写在注释里，不剥会"自己证明自己"（假绿）。
import fs from 'node:fs';
import path from 'node:path';
import process from 'node:process';

const ROOT = process.cwd();
const F = {
  uiH:      'Stelarith-control-qt/src/plugin/plugin_ui.h',
  uiCpp:    'Stelarith-control-qt/src/plugin/plugin_ui.cpp',
  storeCpp: 'Stelarith-control-qt/src/plugin/plugin_ui_store.cpp',
  apiExt:   'Stelarith-control-qt/src/plugin/pluginhost_api_ext.cpp',
  hostH:    'Stelarith-control-qt/src/plugin/pluginhost.h',
  hostCpp:  'Stelarith-control-qt/src/plugin/pluginhost.cpp',
  bridge:   'Stelarith-control-qt/src/plugin/plugin_api_bridge.cpp',
  agentUi:  'Stelarith-control-qt/src/agent_ui.h',
  pages:    'Stelarith-control-qt/qml/shell/AgentPages.js',
  page:     'Stelarith-control-qt/qml/shell/pages/plugins/PluginsUiSection.qml',
  pluginsPage: 'Stelarith-control-qt/qml/shell/pages/AgentPluginsPage.qml',
  row:      'Stelarith-control-qt/qml/shell/pages/PluginUiRow.qml',
  cells:    'Stelarith-control-qt/qml/shell/pages/PluginUiCells.qml',
  cmake:    'Stelarith-control-qt/CMakeLists.txt',
};
const read = (rel) => fs.readFileSync(path.join(ROOT, rel), 'utf8');

// 剥 C/C++/QML 注释（保留行结构与字符位置无关性）
function stripComments(src) {
  let out = '';
  let i = 0;
  let mode = 0; // 0=code 1=line 2=block 3=string 4=char
  while (i < src.length) {
    const c = src[i], n = src[i + 1];
    if (mode === 0) {
      if (c === '/' && n === '/') { mode = 1; i += 2; continue; }
      if (c === '/' && n === '*') { mode = 2; i += 2; continue; }
      if (c === '"') { mode = 3; out += c; i++; continue; }
      if (c === "'") { mode = 4; out += c; i++; continue; }
      out += c; i++;
    } else if (mode === 1) {
      if (c === '\n') { mode = 0; out += c; }
      i++;
    } else if (mode === 2) {
      if (c === '*' && n === '/') { mode = 0; i += 2; continue; }
      if (c === '\n') out += c;
      i++;
    } else {
      out += c;
      if (c === '\\') { out += src[i + 1] ?? ''; i += 2; continue; }
      if ((mode === 3 && c === '"') || (mode === 4 && c === "'")) mode = 0;
      i++;
    }
  }
  return out;
}

let pass = 0, fail = 0;
const ok = (msg) => { pass++; console.log(`  PASS  ${msg}`); };
const bad = (msg, detail) => { fail++; console.log(`  FAIL  ${msg}`); if (detail) console.log(`        ↳ ${detail}`); };
const check = (cond, msg, detail) => { cond ? ok(msg) : bad(msg, detail); };

const uiH = stripComments(read(F.uiH));
const uiCpp = stripComments(read(F.uiCpp));
const storeCpp = stripComments(read(F.storeCpp));
const apiExt = stripComments(read(F.apiExt));
const hostH = stripComments(read(F.hostH));
const hostCpp = stripComments(read(F.hostCpp));
const bridgeCpp = stripComments(read(F.bridge));
const agentUi = stripComments(read(F.agentUi));
const pagesJs = stripComments(read(F.pages));
const pageQml = stripComments(read(F.page));
const pluginsPageQml = stripComments(read(F.pluginsPage));
const rowQml = stripComments(read(F.row));
const cellsQml = stripComments(read(F.cells));
const cmake = stripComments(read(F.cmake));

// 十种节点类型（白名单真源在 plugin_ui.h::PluginUiNodes::types()）
const NODE_TYPES = ['card', 'row', 'text', 'title', 'button', 'toggle', 'input', 'list', 'divider', 'spacer'];

// ── 一、规模常量真源（plugin_ui.h::PluginUiLimits）──────────────────────────
console.log('── 一、规模常量真源（plugin_ui.h）──');
const consts = {};
for (const name of ['kMaxNodes', 'kMaxDepth', 'kMaxJsonBytes', 'kRatePerSec',
                    'kRateBurst', 'kMaxTextChars', 'kMaxIdChars', 'kMaxInputChars']) {
  const m = uiH.match(new RegExp(`static\\s+constexpr\\s+int\\s+${name}\\s*=\\s*([^;]+);`));
  if (m) { consts[name] = m[1].trim(); ok(`PluginUiLimits::${name} = ${consts[name]}`); }
  else bad(`PluginUiLimits::${name} 未声明`, '常量丢了 ⇒ 校验侧要么编不过、要么退回硬编码');
}
check(consts.kMaxNodes === '200', '单棵树节点上限 200', `实际 ${consts.kMaxNodes}`);
check(consts.kMaxDepth === '8', '深度上限 8（根为第 1 层）', `实际 ${consts.kMaxDepth}`);
check(consts.kMaxJsonBytes === '64 * 1024', '归一化 JSON 上限 64KB', `实际 ${consts.kMaxJsonBytes}`);
check(consts.kRatePerSec === '2', '重推限流 2 次/秒', `实际 ${consts.kRatePerSec}`);
check(consts.kRateBurst === '4', '突发桶 4', `实际 ${consts.kRateBurst}`);

// ── 二、节点白名单（plugin_ui.cpp::kSpecs 表 ↔ 拍平产物）────────────────────
// ⚠️ 白名单真源是 `const PropSpec kSpecs[]` 这张表（plugin_ui.h 只声明 types() 接口）。
//    断言必须打表本身：加一类节点 = 加一行表，若只查头文件会永远绿。
console.log('── 二、节点白名单十种 ──');
{
  const specsAt = uiCpp.indexOf('const PropSpec kSpecs[]');
  const specs = specsAt >= 0 ? uiCpp.slice(specsAt, uiCpp.indexOf('};', specsAt)) : '';
  check(specs.length > 0, 'kSpecs 表可定位', `at=${specsAt}`);
  for (const t of NODE_TYPES) {
    check(new RegExp(`\\{"${t}"\\s*,`).test(specs), `kSpecs 表含 "${t}"`);
  }
  // 表里每种类型都要带三个约束字段（children / needsId / maxChildren），
  // 漏写会让该类型既不校验子节点数也不要求 id —— 静默洞。
  const rows = (specs.match(/\{"[a-z]+"\s*,/g) || []).length;
  check(rows === NODE_TYPES.length, `kSpecs 正好 ${NODE_TYPES.length} 行`, `实际 ${rows}`);
  // struct PropSpec 在 plugin_ui.cpp 的匿名 namespace 里（不是头文件）——
  // 断言按实际真源走，别照着"应该有"猜。
  check(/struct\s+PropSpec\s*\{[^}]*needsId[^}]*\}/s.test(uiCpp) &&
        /struct\s+PropSpec\s*\{[^}]*maxChildren[^}]*\}/s.test(uiCpp),
        'PropSpec 有 needsId / maxChildren 字段（plugin_ui.cpp 匿名 namespace）');
}
// 拍平必须真的产出这九种 kind（QML 的 visible 判据集合必须与它一致）
const ROLE_KINDS = ['section', 'text', 'title', 'button', 'toggle', 'input', 'listitem', 'divider', 'spacer'];
for (const k of ROLE_KINDS) {
  check(new RegExp(`r\\.kind\\s*=\\s*QStringLiteral\\("${k}"\\)`).test(uiCpp),
        `拍平产出 kind="${k}"`);
}
check(/\br\.kind\s*=\s*QStringLiteral\("row"\)/.test(uiCpp), '拍平产出 kind="row"（横向单元行）');

// ── 三、校验真的在拦（不是只声明常量）──────────────────────────────────────
console.log('── 三、校验执行侧（plugin_ui.cpp）──');
check(/PluginUiValidation::validate\s*\(/.test(uiCpp) || /bool\s+validate\s*\(/.test(uiCpp),
      'validate() 存在（白名单/规模/深度都在这里）');
check(/kMaxNodes/.test(uiCpp), '节点数用 kMaxNodes 判');
check(/kMaxDepth/.test(uiCpp), '深度用 kMaxDepth 判');
check(/kMaxTextChars/.test(uiCpp), '文案用 kMaxTextChars 截断');
check(/kMaxIdChars/.test(uiCpp), '节点 id 用 kMaxIdChars 截断');
check(/row 子节点最多 4 个/.test(uiCpp), 'row 子节点上限 4 是**真 if 分支**（有拒绝文案）');
check(/必须带 id（无 id 无法回传事件）/.test(uiCpp), 'button/toggle/input 缺 id 会被拒（有拒绝文案）');

// ── 四、模型 role ↔ QML 属性名（改名不跟 = 整页空行，静默）──────────────────
console.log('── 四、roleNames ↔ QML 属性名 ──');
const ROLE_NAMES = ['kind', 'nodeId', 'text', 'hint', 'value', 'icon', 'checked', 'disabled', 'level'];
for (const r of ROLE_NAMES) {
  check(new RegExp(`"${r}"`).test(uiCpp), `roleNames 含 "${r}"`);
}
// 页里逐条赋值必须覆盖这些 role（少一个 = 那一列永远空）
for (const r of ROLE_NAMES) {
  // icon 在 QML 侧刻意不画（插件给自由字符串，端侧无图标白名单）
  if (r === 'icon') continue;
  check(new RegExp(`\\b${r}\\s*:\\s*model\\.${r}\\b`).test(pageQml),
        `PluginUiPage 从 model.${r} 取值喂给行渲染器`);
}
check(!/row\.icon/.test(rowQml), '行渲染器不消费 icon（画错是空白方块，比不画更糟）');

// ── 五、渲染器覆盖全部 kind（加一类节点而渲染器不跟 = 静默吞掉）──────────────
console.log('── 五、渲染器覆盖 ──');
for (const k of ROLE_KINDS) {
  check(new RegExp(`row\\.kind\\s*===\\s*"${k}"`).test(rowQml),
        `PluginUiRow 有 kind==="${k}" 的渲染件`);
}
check(/row\.kind\s*===\s*"row"/.test(rowQml), 'PluginUiRow 有 kind==="row" 的渲染件');
check(/PluginUiCells/.test(rowQml), 'row 交给 PluginUiCells（拆出以守 200 行红线）');
check(/pluginUi\.sendEvent\s*\(/.test(rowQml), '按钮/开关/输入通过 pluginUi.sendEvent 回传');
check(!/pluginUi\.sendEvent\s*\(\s*""/.test(rowQml), 'sendEvent 不传空 nodeId 字面量（无效节点）');

// ── 六、事件回传全程接线（2026-11-05 修的那个 bug 的永久护栏）───────────────
console.log('── 六、事件回传接线（QML → 插件 socket）──');
check(/void\s+sendEvent\s*\(/.test(stripComments(read(F.uiH))), 'PluginUiStore::sendEvent 声明');
check(/emit\s+uiEvent\s*\(/.test(storeCpp), 'sendEvent 里 emit uiEvent');
check(/if\s*\(m_current\.isEmpty\(\)\s*\|\|\s*nodeId\.isEmpty\(\)\)\s*return/.test(storeCpp),
      '空插件/空 nodeId 早退（否则 emit 一堆无效事件）');
check(/signal:\s*void\s+onUiEvent|void\s+onUiEvent\s*\(/.test(hostH), 'PluginHost::onUiEvent 声明存在');
check(/PluginHost::onUiEvent\s*\(/.test(apiExt), 'PluginHost::onUiEvent 实现存在');
check(/connect\s*\(\s*PluginUiStore::instance\(\)\s*,\s*&PluginUiStore::uiEvent\s*,\s*this\s*,\s*&PluginHost::onUiEvent\s*\)/
        .test(hostCpp), '构造函数里 connect(uiEvent → onUiEvent)（漏了 = 点了插件收不到）');
check(/ui_event/.test(apiExt), '回传帧 type 是 "ui_event"（插件侧契约）');
check(/m_byId\.value\s*\(\s*pluginId\s*\)/.test(apiExt), '按 pluginId 找连接（不是猜当前插件）');

// ── 七、入口：context property + 页声明 + 构建注册 ──────────────────────────
console.log('── 七、入口与构建注册 ──');
check(/setContextProperty\s*\(\s*QStringLiteral\("pluginUi"\)\s*,\s*PluginUiStore::instance\(\)\s*\)/
        .test(agentUi), 'agent_ui.h 注册 context property pluginUi');
check((agentUi.match(/setContextProperty\s*\(\s*QStringLiteral\("pluginUi"\)/g) || []).length === 1,
      'pluginUi 只注册一次（第二份 = 两套真源必然漂移）');
// 2026-11-08（用户 m02698 红批注 B）：独立的 pluginui 页**已并入「插件」页**。
// 门禁跟着改成"不许再冒出来"——两格导航是现场分不清该点哪个的根源。
check(!/id:\s*"pluginui"/.test(pagesJs), 'AgentPages.js 不再声明独立 pluginui 页（已并入 plugins）');
check(/entry:\s*"pages\/AgentPluginsPage\.qml"/.test(pagesJs), 'plugins 页 entry 仍指向 AgentPluginsPage.qml');
check(/PluginsUiSection\s*\{/.test(pluginsPageQml), '插件页挂载 PluginsUiSection（界面渲染区）');
check(/import\s+"plugins"/.test(pluginsPageQml), '插件页 import "plugins" 目录');
for (const [f, label] of [['plugin_ui.cpp', 'plugin_ui.cpp'], ['plugin_ui.h', 'plugin_ui.h（含 Q_OBJECT，不列不生成 moc）'],
                          ['plugin_ui_store.cpp', 'plugin_ui_store.cpp']]) {
  check(cmake.includes(f), `CMakeLists 注册 ${label}`);
}
check(/uiSet/.test(bridgeCpp) && /uiClear/.test(bridgeCpp), 'plugin_api_bridge 转交 uiSet/uiClear');

// ── 八、反向检查（不许出现第二条不合格的路径）──────────────────────────────
console.log('── 八、反向检查 ──');
check(!/QtQuick\.Controls/.test(pageQml) && !/QtQuick\.Controls/.test(rowQml) && !/QtQuick\.Controls/.test(cellsQml),
      '三个 QML 都不用 QtQuick.Controls（真机事故：ScrollBar is not a type）');
check(!/JSON\.parse/.test(pageQml) && !/JSON\.parse/.test(rowQml) && !/JSON\.parse/.test(cellsQml),
      'QML 不解析 JSON（§10.9 封杀令）');
check(!/XMLHttpRequest|WebSocket|fetch\s*\(/.test(pageQml), 'QML 不连网（§10.9 封杀令）');
check(!/pluginUi\s*\.\s*setTree/.test(pageQml), 'QML 不写树（只能读：写权限在插件侧）');
check(!/m_api\.uiSet\s*\(/.test(hostCpp), 'pluginhost 不直连 uiSet（必须经桥/扩展，便于审计）');

console.log(`\n════ ${pass} 通过 / ${fail} 失败 ════`);
process.exit(fail ? 1 : 0);
