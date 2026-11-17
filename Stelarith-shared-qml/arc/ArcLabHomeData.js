.pragma library
// ArcLabHomeData.js —— 设备为中心的纯数据桥（v0.6.72-arc-lab · 2026-11-16）
// QML 只画：不连网、不读时钟、不解析 JSON、不生成课表、不绑定账号。

var DOMAINS = [
    { key: 'device',  upstream: 'Dashboard', page: '设备首页', evidence: '本机状态与校区绑定阶段' },
    { key: 'campus',  upstream: 'Customers', page: '校区绑定', evidence: '服务端钉死的校区清单' },
    { key: 'content', upstream: 'Team',      page: '班级内容', evidence: '已收到的班级相关内容清单' },
    { key: 'access',  upstream: 'Billing',   page: '接入边界', evidence: '最小权限链与扫码口径' },
    { key: 'adapt',   upstream: 'Settings',  page: '适配验收', evidence: '5/17 逐屏判据' }
];

function _arr(v) { return Object.prototype.toString.call(v) === '[object Array]' ? v.slice() : []; }
function _txt(v, d) { return (v === undefined || v === null || v === '') ? (d || '') : String(v); }
function _num(v, d) { var n = Number(v); return n === n ? n : (d || 0); }
function _bool(v) { return v === true; }

function build(snapshot) {
    var s = snapshot || {};
    var deviceName = _txt(s.deviceName, '本机设备');
    var campusName = _txt(s.campusName, '');
    if (campusName === '—') campusName = '';
    var campusBound = campusName !== '';
    var campusState = campusBound ? '已绑定校区' : '待绑定校区';
    var campusEvidence = campusBound
        ? campusName + ' · 设备身份不依赖账号'
        : '本机独立运行 · 随时可注册绑定校区';

    var servers = _arr(s.campusServers);
    var campusOptions = [];
    for (var i = 0; i < servers.length; ++i) {
        var srv = servers[i] || {};
        var base = _txt(srv.base, '');
        if (base === '') continue;
        campusOptions.push({ value: base, label: _txt(srv.name, '未命名校区'), disabled: false });
    }
    var currentBase = _txt(s.campusBase, campusBound && campusOptions.length > 0 ? campusOptions[0].value : '');

    var rawContents = _arr(s.classContents);
    var contents = [];
    for (var j = 0; j < rawContents.length; ++j) {
        var c = rawContents[j] || {};
        contents.push({
            kind: _txt(c.kind, '内容'),
            title: _txt(c.title, '未命名'),
            source: _txt(c.source, '校区服务'),
            scope: _txt(c.scope, '本班'),
            state: _txt(c.state, '已收到'),
            at: _txt(c.at, '—')
        });
    }

    var tiles = [
        { label: '本机运行', value: _bool(s.online) ? '独立运行' : '离线可用', note: '不依赖管理端在场', ok: true },
        { label: '账号绑定', value: '无需账号', note: '设备本身就是主体', ok: true },
        { label: '校区绑定', value: campusState, note: campusEvidence, ok: campusBound },
        { label: '班级内容', value: String(contents.length) + ' 条', note: '接受班级相关内容', ok: contents.length > 0 }
    ];
    var steps = [
        { title: '设备已就绪', note: '本机可独立运行，不必绑定账号', state: '完成' },
        { title: '选择校区服务', note: '校区清单由宿主注入；UI 不连网、不猜地址', state: campusOptions.length > 0 ? '可选' : '待注入' },
        { title: campusState, note: campusBound ? '已记录校区归属；仍能随时改绑' : '随时可注册绑定校区', state: campusBound ? '完成' : '待操作' }
    ];
    var scope = [
        { title: '本机独立运行', note: '默认可用，不依赖账号登录', allowed: true },
        { title: '绑定校区', note: '设备状态写归属，不改账号', allowed: true },
        { title: '接受班级相关内容', note: '只接收本班、本校区下发内容', allowed: true },
        { title: '老师扫码绑定班级', note: '唯一人工接入渠道：class-scan', allowed: true },
        { title: '超管 / 批量 / 建班', note: '不开放；管理端不具备这些操作', allowed: false }
    ];
    var notes = [
        '设备是中心：不绑定账号，本身就是一台随时可以注册绑定的状态。',
        '需要绑定校区：绑定的是设备归属，不是账号注册；校区清单由宿主注入。',
        '班级相关内容只由已绑定校区下发；本页不生成档案、不编课表。',
        'NIST least privilege：老师扫码只够绑定班级，不给超管与批量。',
        'Screenly dayparting / ClassIsland 组件配置方案：一份配置 + 一条判据 + 一个优先级。',
        'Martin Fowler canary release：逐步放量降低风险；实验层按版本号命名 issue，不替现役主壳发版。'
    ];

    var total = _num(s.totalDomains, 17);
    if (total <= 0) total = 17;
    var percent = (DOMAINS.length / total * 100).toFixed(1) + '%';
    var domainRows = [];
    for (var k = 0; k < DOMAINS.length; ++k) {
        domainRows.push({
            key: DOMAINS[k].key,
            upstream: DOMAINS[k].upstream,
            page: DOMAINS[k].page,
            evidence: DOMAINS[k].evidence,
            judge: '真实例化 · 真注入 · 双端一致 · 截图可验'
        });
    }

    return {
        device: {
            name: deviceName,
            online: _bool(s.online),
            campusName: campusName,
            campusState: campusState,
            campusEvidence: campusEvidence,
            mode: _txt(s.role, '本机独立运行')
        },
        campus: {
            options: campusOptions,
            currentBase: currentBase,
            bound: campusBound,
            name: campusName,
            state: campusState,
            evidence: campusEvidence,
            note: '绑定动作由 C++ / 后端执行；QML 只发信号。'
        },
        tiles: tiles,
        steps: steps,
        contents: contents,
        contentCount: contents.length,
        scope: scope,
        notes: notes,
        domains: domainRows,
        adapted: DOMAINS.length,
        total: total,
        percent: percent
    };
}
