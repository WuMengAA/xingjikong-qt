.pragma library
// ArcLabData.js —— 上游 ArcAdminApp 的只读数据适配。
// 只把宿主注入的设备快照装进 SaaS 模板字段；不编营收、不编客户、不编发票。
function _arr(v) { return Object.prototype.toString.call(v) === '[object Array]' ? v.slice() : []; }
function _txt(v, d) { return (v === undefined || v === null || v === '') ? (d || '') : String(v); }
function _num(v, d) { var n = Number(v); return n === n ? n : (d || 0); }
function _bool(v) { return v === true; }

function build(snapshot) {
    var s = snapshot || {};
    var deviceName = _txt(s.deviceName, '本机设备');
    var campusName = _txt(s.campusName, '待绑定校区');
    if (campusName === '—') campusName = '待绑定校区';
    var online = _bool(s.online);
    var contents = _arr(s.classContents);
    var servers = _arr(s.campusServers);
    var customers = [];
    for (var i = 0; i < servers.length; ++i) {
        var srv = servers[i] || {};
        customers.push({
            name: _txt(srv.name, '未命名校区'),
            email: _txt(srv.base, '未注入地址'),
            company: '校区服务',
            plan: '设备绑定',
            status: campusName === _txt(srv.name, '') ? '当前校区' : '可选校区',
            country: '宿主注入'
        });
    }
    if (customers.length === 0) {
        customers.push({ name: campusName, email: '校区清单待注入', company: '校区服务', plan: '设备绑定', status: '等待宿主', country: '本地' });
    }
    return {
        dashboard: {
            kpis: [
                { label: '本机运行', value: online ? 1 : 0, prefix: '', suffix: online ? ' 台' : ' 离线', decimals: 0, change: '', context: '设备独立运行，不依赖账号', sparkValues: [], up: true },
                { label: '校区绑定', value: campusName === '待绑定校区' ? 0 : 1, prefix: '', suffix: campusName === '待绑定校区' ? ' 待绑定' : ' 已绑定', decimals: 0, change: '', context: '设备状态，不是账号状态', sparkValues: [], up: true },
                { label: '班级内容', value: contents.length, prefix: '', suffix: ' 条', decimals: 0, change: '', context: '接受班级相关内容', sparkValues: [], up: true },
                { label: '适配比例', value: 29.4, prefix: '', suffix: '%', decimals: 1, change: '', context: '5/17 个上游导航域', sparkValues: [], up: true }
            ],
            days: [], revenue: [], previous: [],
            context: '设备中心 · 无时序采集不画趋势线'
        },
        customers: customers,
        workspace: {
            name: campusName,
            seatLimit: 4,
            owner: deviceName,
            ownerRole: '设备主体 · 无需账号',
            members: [
                { name: '本机运行', email: '独立运行', role: '默认可用', current: true },
                { name: '账号绑定', email: '无需账号', role: '不开放', current: false },
                { name: '校区绑定', email: campusName, role: '随时可注册绑定', current: false },
                { name: '班级内容', email: String(contents.length) + ' 条', role: '接收状态', current: false }
            ],
            invites: [], roles: [], permissionGroups: []
        },
        billing: {
            plan: '实验性布局', seats: '0 份发票', price: '—', renews: '—',
            paymentMethod: '无交易', expires: 'v0.6.72-arc-lab',
            billingEmail: 'issue 需用户转达移植方', invoices: []
        }
    };
}
