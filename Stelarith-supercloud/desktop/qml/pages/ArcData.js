// README §0.2 的接法里，ArcAdminApp 吃四个数据源（SampleData.js 的形状）。
//
// 这里把它们换成**本实例的真读数**：不编营收、不编客户、不编发票。
// 做法是「领域重映射」——把 SaaS 模板的字段借来装运维读数，
// 每个映射都在下面写了依据。没时序数据就留空数组，让图表自己不画，
// 而不是造一条好看的曲线（那是整个项目十几批一直在避免的事）。
//
// 纯函数：接收 Backend 对象，返回四个数据对象。不碰 QML 状态，便于单测。
.pragma library

function _num(v, d) {
    var n = Number(v);
    return (n === n) ? n : (d || 0);
}

function _bytes(n) {
    n = _num(n, 0);
    if (n <= 0) return "0 B";
    var u = ["B", "KB", "MB", "GB"], i = 0;
    while (n >= 1024 && i < u.length - 1) { n /= 1024; i++; }
    return (n >= 100 ? n.toFixed(0) : n.toFixed(1)) + " " + u[i];
}

function _when(s) {
    return s ? String(s).replace("T", " ").replace("Z", "") : "—";
}

function _status(s) {
    if (s === "active") return "可用";
    if (s === "usedup") return "用完";
    if (s === "expired") return "过期";
    if (s === "revoked") return "作废";
    return s || "—";
}

// SaaS「Customers」→ 本实例的**接入凭证**。字段一一重命名，不造行。
function customers(B) {
    var xs = B.enrollItems || [], out = [];
    for (var i = 0; i < xs.length; i++) {
        var it = xs[i] || {};
        out.push({
            name: it.label || "未命名",
            email: it.code || "—",
            company: it.kind === "batch" ? "批量" : "单机",
            plan: it.maxUses ? (String(it.used || 0) + "/" + String(it.maxUses)) : "不限次",
            status: _status(it.status),
            country: _when(it.expiresAt)
        });
    }
    return out;
}

// SaaS「Dashboard KPI」→ 本实例四个真读数。
// days/revenue/previous 刻意留空：没有时序采集就不画趋势（ArcLineChart 与
// ArcSparkline 都有 length<2 的保护，空数组是安全的，不会报错）。
function dashboard(B) {
    var sp = B.setup || {}, en = B.enrollSummary || {}, baks = B.backupItems || [];
    return {
        kpis: [
            { label: "初始化完成", value: _num(sp.done, 0), prefix: "",
              suffix: "/" + _num(sp.total, 5), decimals: 0, change: "" },
            { label: "已签发凭证", value: _num(en.total, 0), prefix: "",
              suffix: " 张", decimals: 0, change: "" },
            { label: "已接入设备", value: _num(en.devices, 0), prefix: "",
              suffix: " 台", decimals: 0, change: "" },
            { label: "备份份数", value: baks.length, prefix: "",
              suffix: " 份", decimals: 0, change: "" }
        ],
        days: [], revenue: [], previous: [],
        context: "本实例实时读数 · 无时序采集，不画趋势线"
    };
}

// SaaS「Workspace / Team」→ 站点身份 + 四把令牌（把成员表借来当令牌清单）。
function workspace(B) {
    var site = B.site || {}, cloud = B.cloud || {}, toks = B.tokens || {};
    var labels = [
        ["deviceToken", "设备令牌", "教室机接入"],
        ["adminToken", "管理端令牌", "管理端"],
        ["ticketSecret", "票据密钥", "票据签名 / 备份口令"],
        ["consoleToken", "控制台令牌", "控制台登录"]
    ];
    var members = [];
    for (var i = 0; i < labels.length; i++) {
        var t = toks[labels[i][0]] || {};
        members.push({
            name: labels[i][1],
            email: t.masked ? (t.masked + "  " + (_num(t.length, 0)) + " 字符") : "未生成",
            role: labels[i][2],
            current: i === 0
        });
    }
    return {
        name: site.name || "未命名站点",
        seatLimit: 4,
        owner: "超级云端",
        ownerRole: (cloud.running === true) ? "运行中" : "未运行",
        members: members,
        invites: [], roles: [], permissionGroups: []
    };
}

// SaaS「Billing / Invoices」→ 备份策略与已有备份清单。
function billing(B) {
    var cfg = B.backup || {}, baks = B.backupItems || [], inv = [];
    for (var i = 0; i < baks.length; i++) {
        var b = baks[i] || {};
        inv.push({
            id: b.name || "—",
            date: _when(b.mtime),
            amount: _bytes(b.bytes),
            status: String(b.name || "").slice(-6) === ".vault" ? "加密" : "明文"
        });
    }
    return {
        plan: cfg.enabled === false ? "自动备份关闭" : "自动备份开启",
        seats: baks.length + " 份备份",
        price: "—",
        renews: "每 " + _num(cfg.intervalMinutes, 0) + " 分钟",
        paymentMethod: cfg.encrypt === false ? "明文" : "加密",
        expires: "保留 " + _num(cfg.keep, 0) + " 份",
        billingEmail: cfg.remoteDir || "只留本地",
        invoices: inv
    };
}

function build(B) {
    return {
        dashboard: dashboard(B),
        customers: customers(B),
        workspace: workspace(B),
        billing: billing(B)
    };
}
