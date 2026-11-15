#include "ConsoleBackend.h"

#include <QCoreApplication>
#include <QDir>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QProcess>
#include <QProcessEnvironment>
#include <QStandardPaths>
#include <QTimer>

// 找包根：从可执行文件所在目录往上走，最多 6 层。
// 判据是「同时存在 supercloud.py 与 supercloud/ 目录」——只看其中一个会误判：
// 安装目录里可能有同名的 supercloud 文件夹（比如日志目录）。
static QString probeRootFrom(const QString &start)
{
    QDir d(start);
    for (int i = 0; i < 7; ++i) {
        if (d.exists(QStringLiteral("supercloud.py")) && d.exists(QStringLiteral("supercloud")))
            return d.absolutePath();
        if (!d.cdUp())
            break;
    }
    return QString();
}

ConsoleBackend::ConsoleBackend(QObject *parent)
    : QObject(parent)
{
    m_root = findRoot();
    m_python = findPython(m_root);
    // 首次刷新放到事件循环里：构造函数里跑子进程会让窗口迟迟不出来，
    // 而「双击了两秒没反应」最容易被当成崩溃。
    QTimer::singleShot(0, this, &ConsoleBackend::refresh);
}

ConsoleBackend::~ConsoleBackend()
{
    if (m_proc) {
        // 析构里不能等：直接在子进程还活着时 kill，让它随父进程一起被收掉。
        if (m_proc->state() != QProcess::NotRunning)
            m_proc->kill();
        delete m_proc;
    }
}

QString ConsoleBackend::findRoot() const
{
    const QString env = qEnvironmentVariable("STE_SUPERCLOUD_ROOT");
    if (!env.isEmpty()) {
        const QString r = probeRootFrom(env);
        if (!r.isEmpty())
            return r;
    }
    QString r = probeRootFrom(QCoreApplication::applicationDirPath());
    if (!r.isEmpty())
        return r;
    r = probeRootFrom(QDir::currentPath());
    if (!r.isEmpty())
        return r;
    r = probeRootFrom(QFileInfo(QCoreApplication::applicationDirPath()).absolutePath());
    if (!r.isEmpty())
        return r;
    return QString();
}

QString ConsoleBackend::findPython(const QString &root) const
{
    const QString env = qEnvironmentVariable("STE_SUPERCLOUD_PYTHON");
    if (!env.isEmpty() && QFileInfo::exists(env))
        return env;
    if (!root.isEmpty()) {
        const QStringList cands = {
            root + QStringLiteral("/runtime/python/python.exe"),
            root + QStringLiteral("/runtime/python/pythonw.exe"),
        };
        for (const QString &c : cands)
            if (QFileInfo::exists(c))
                return c;
    }
    return QStandardPaths::findExecutable(QStringLiteral("python"));
}

// ── 命令队列：单飞，UI 永不阻塞 ───────────────────────────────────
void ConsoleBackend::enqueue(const Command &c)
{
    m_queue.enqueue(c);
    updateBusy();
    if (!m_running)
        startNext();
}

void ConsoleBackend::startNext()
{
    if (m_queue.isEmpty()) {
        updateBusy();
        return;
    }
    if (m_python.isEmpty()) {
        setError(QStringLiteral("找不到 Python 运行时：包内 runtime/python 不存在，PATH 里也没有 python"));
        m_queue.clear();
        updateBusy();
        return;
    }
    if (m_root.isEmpty()) {
        setError(QStringLiteral("找不到包根（supercloud.py 所在目录）。可用 STE_SUPERCLOUD_ROOT 指定"));
        m_queue.clear();
        updateBusy();
        return;
    }

    m_current = m_queue.dequeue();
    m_stdout.clear();
    m_stderr.clear();
    m_finished = false;

    QProcess *p = new QProcess(this);
    m_proc = p;
    p->setWorkingDirectory(m_root);
    // 只继承最小环境：宿主机上残留的 CLOUD_WS_PORT 之类会静默覆盖配置，
    // 界面上的表现是「改完端口重启没生效」，极难查。
    QProcessEnvironment env = QProcessEnvironment::systemEnvironment();
    env.insert(QStringLiteral("PYTHONIOENCODING"), QStringLiteral("utf-8"));
    env.insert(QStringLiteral("PYTHONUNBUFFERED"), QStringLiteral("1"));
    p->setProcessEnvironment(env);

    connect(p, &QProcess::readyReadStandardOutput, this, [this, p]() {
        m_stdout += p->readAllStandardOutput();
    });
    connect(p, &QProcess::readyReadStandardError, this, [this, p]() {
        m_stderr += p->readAllStandardError();
    });
    connect(p, &QProcess::finished, this,
            [this](int code, int status) { onFinished(code, status); });
    connect(p, &QProcess::errorOccurred, this,
            [this](QProcess::ProcessError) { onProcError(); });

    m_timeout = new QTimer(this);
    m_timeout->setSingleShot(true);
    connect(m_timeout, &QTimer::timeout, this, &ConsoleBackend::onTimeout);

    m_running = true;
    updateBusy();
    p->start(m_python, QStringList{ m_root + QStringLiteral("/supercloud.py") } + m_current.args);
    if (!m_current.stdinData.isEmpty()) {
        p->write(m_current.stdinData);
        p->closeWriteChannel();
    }
    m_timeout->start(m_current.timeoutMs);
}

void ConsoleBackend::onTimeout()
{
    if (!m_proc || !m_running)
        return;
    setError(QStringLiteral("命令超时（%1 ms）：supercloud.py %2")
                 .arg(m_current.timeoutMs).arg(m_current.args.join(QLatin1Char(' '))));
    m_proc->kill();
    // finished 信号仍会来，由它统一收尾
}

void ConsoleBackend::onProcError()
{
    if (m_finished || !m_proc)
        return;
    // start 失败时 finished 不一定发，这里兜住
    if (m_proc->state() == QProcess::NotRunning) {
        setError(QStringLiteral("启动 Python 失败：%1").arg(m_proc->errorString()));
        finishCommand(false);
    }
}

void ConsoleBackend::onFinished(int exitCode, int exitStatus)
{
    if (m_finished)
        return;
    m_finished = true;
    if (m_timeout) {
        m_timeout->stop();
        m_timeout->deleteLater();
        m_timeout = nullptr;
    }
    // 补读一次，避免 finished 时缓冲区还有残留
    if (m_proc) {
        m_stdout += m_proc->readAllStandardOutput();
        m_stderr += m_proc->readAllStandardError();
    }
    const bool ok = (exitStatus == QProcess::NormalExit) && (exitCode == 0);
    if (!ok) {
        const QString err = QString::fromUtf8(m_stderr).trimmed();
        setError(err.isEmpty() ? QStringLiteral("命令失败：exit %1").arg(exitCode) : err);
    } else {
        setError(QString());
    }
    finishCommand(ok);
}

void ConsoleBackend::finishCommand(bool ok)
{
    const Command c = m_current;
    const QByteArray out = m_stdout;

    if (m_proc) {
        m_proc->deleteLater();
        m_proc = nullptr;
    }
    m_running = false;

    if (ok && !out.isEmpty()) {
        switch (c.kind) {
        case Refresh:
            applySnapshot(out);
            break;
        case Act: {
            QJsonParseError e{};
            const QJsonDocument d = QJsonDocument::fromJson(out, &e);
            QString msg = QStringLiteral("完成");
            if (e.error == QJsonParseError::NoError && d.isObject())
                msg = d.object().value(QStringLiteral("message")).toString(msg);
            emit actionDone(c.op, true, msg);
            emit operationDone(c.op, true, msg);
            break;
        }
        case ConfigApply: {
            QJsonParseError e{};
            const QJsonDocument d = QJsonDocument::fromJson(out, &e);
            QString msg = QStringLiteral("已保存");
            if (e.error == QJsonParseError::NoError && d.isObject())
                msg = d.object().value(QStringLiteral("message")).toString(msg);
            emit configApplied(true, msg);
            emit operationDone(QStringLiteral("config"), true, msg);
            break;
        }
        case TokensRegen: {
            QJsonParseError e{};
            const QJsonDocument d = QJsonDocument::fromJson(out, &e);
            QString msg = QStringLiteral("四把令牌已重新生成");
            if (e.error == QJsonParseError::NoError && d.isObject())
                msg = d.object().value(QStringLiteral("message")).toString(msg);
            emit tokensRegenerated(true, msg);
            emit operationDone(QStringLiteral("tokens"), true, msg);
            break;
        }
        case EnrollIssue: {
            QJsonParseError e{};
            const QJsonDocument d = QJsonDocument::fromJson(out, &e);
            const QString code = (e.error == QJsonParseError::NoError && d.isObject())
                                     ? d.object().value(QStringLiteral("code")).toString() : QString();
            emit enrollIssued(code);
            emit operationDone(QStringLiteral("enroll-issue"), !code.isEmpty(),
                               code.isEmpty() ? QStringLiteral("签发失败") : QStringLiteral("已签发"));
            break;
        }
        case EnrollRevoke:
            emit operationDone(QStringLiteral("enroll-revoke"), true, QStringLiteral("已作废"));
            break;
        case SetupApply:
            emit operationDone(QStringLiteral("setup"), true, QStringLiteral("已保存首次配置"));
            break;
        }
    } else if (!ok) {
        // 失败也要把信号发全，否则 QML 侧的按钮永远停在「执行中」
        switch (c.kind) {
        case Act:
            emit actionDone(c.op, false, m_lastError);
            break;
        case ConfigApply:
            emit configApplied(false, m_lastError);
            break;
        case TokensRegen:
            emit tokensRegenerated(false, m_lastError);
            break;
        case EnrollIssue:
            emit enrollIssued(QString());
            break;
        default:
            break;
        }
        emit operationDone(QString(), false, m_lastError);
    }

    // 任何写操作完成后都自动刷一次快照，让界面读数立刻跟上。
    // Refresh 自己不再排 Refresh，避免无限循环。
    if (c.kind != Refresh) {
        Command r;
        r.kind = Refresh;
        r.args = { QStringLiteral("snapshot"), QStringLiteral("--lines"), QStringLiteral("200") };
        r.timeoutMs = 30000;
        m_queue.enqueue(r);
    }
    updateBusy();
    startNext();
}

void ConsoleBackend::updateBusy()
{
    setBusy(m_running || !m_queue.isEmpty());
}

// ── 对外槽：只排队，不等 ──────────────────────────────────────────
void ConsoleBackend::refresh()
{
    // 刷新已经在队列里/正在跑就别重复排（顶栏 5 秒轮询会撞上）
    if (m_running && m_current.kind == Refresh)
        return;
    for (const Command &c : m_queue)
        if (c.kind == Refresh)
            return;
    Command c;
    c.kind = Refresh;
    c.args = { QStringLiteral("snapshot"), QStringLiteral("--lines"), QStringLiteral("200") };
    c.timeoutMs = 30000;
    enqueue(c);
}

void ConsoleBackend::act(const QString &op)
{
    Command c;
    c.kind = Act;
    c.args = { QStringLiteral("act"), op };
    c.op = op;
    c.timeoutMs = 180000;   // 重启云端可能要等旧进程退干净
    enqueue(c);
}

void ConsoleBackend::applySetup(const QString &site, const QString &school,
                                const QString &base, const QString &bindHost,
                                int bindPort, int consolePort)
{
    Command c;
    c.kind = SetupApply;
    c.args = { QStringLiteral("setup-apply"),
               QStringLiteral("--site"), site,
               QStringLiteral("--school"), school,
               QStringLiteral("--base"), base,
               QStringLiteral("--bind-host"), bindHost,
               QStringLiteral("--bind-port"), QString::number(bindPort),
               QStringLiteral("--console-port"), QString::number(consolePort) };
    c.timeoutMs = 30000;
    enqueue(c);
}

void ConsoleBackend::applyConfig(const QVariantMap &patch)
{
    const QJsonObject o = QJsonObject::fromVariantMap(patch);
    Command c;
    c.kind = ConfigApply;
    c.args = { QStringLiteral("config-apply"), QStringLiteral("--stdin") };
    c.stdinData = QJsonDocument(o).toJson(QJsonDocument::Compact);
    c.timeoutMs = 30000;
    enqueue(c);
}

void ConsoleBackend::regenTokens()
{
    Command c;
    c.kind = TokensRegen;
    c.args = { QStringLiteral("tokens-regen") };
    c.timeoutMs = 30000;
    enqueue(c);
}

void ConsoleBackend::enrollIssue(const QString &label, const QString &kind, int uses, int ttl)
{
    Command c;
    c.kind = EnrollIssue;
    c.args = { QStringLiteral("enroll-issue"),
               QStringLiteral("--label"), label,
               QStringLiteral("--kind"), kind,
               QStringLiteral("--uses"), QString::number(uses),
               QStringLiteral("--ttl"), QString::number(ttl) };
    c.timeoutMs = 30000;
    enqueue(c);
}

void ConsoleBackend::enrollRevoke(const QString &id)
{
    if (id.isEmpty())
        return;
    Command c;
    c.kind = EnrollRevoke;
    c.args = { QStringLiteral("enroll-revoke"), QStringLiteral("--id"), id,
               QStringLiteral("--reason"), QStringLiteral("桌面控制台") };
    c.timeoutMs = 30000;
    enqueue(c);
}

void ConsoleBackend::applySnapshot(const QByteArray &raw)
{
    QJsonParseError err{};
    const QJsonDocument doc = QJsonDocument::fromJson(raw, &err);
    if (err.error != QJsonParseError::NoError || !doc.isObject()) {
        setError(QStringLiteral("快照 JSON 解析失败：%1").arg(err.errorString()));
        return;
    }
    const QJsonObject o = doc.object();
    m_site = o.value(QStringLiteral("site")).toObject().toVariantMap();
    m_network = o.value(QStringLiteral("network")).toObject().toVariantMap();
    m_tls = o.value(QStringLiteral("tls")).toObject().toVariantMap();
    m_relay = o.value(QStringLiteral("relay")).toObject().toVariantMap();
    m_backup = o.value(QStringLiteral("backup")).toObject().toVariantMap();
    m_console = o.value(QStringLiteral("console")).toObject().toVariantMap();
    m_cloud = o.value(QStringLiteral("cloud")).toObject().toVariantMap();
    m_probe = o.value(QStringLiteral("probe")).toObject().toVariantMap();
    m_doctor = o.value(QStringLiteral("doctor")).toObject().toVariantMap();
    m_setup = o.value(QStringLiteral("setup")).toObject().toVariantMap();
    m_tokens = o.value(QStringLiteral("tokens")).toObject().toVariantMap();
    const QJsonObject en = o.value(QStringLiteral("enroll")).toObject();
    m_enrollSummary = en.value(QStringLiteral("summary")).toObject().toVariantMap();
    m_enrollItems = en.value(QStringLiteral("items")).toArray().toVariantList();
    m_backupItems = o.value(QStringLiteral("backups")).toArray().toVariantList();
    m_cloudLog = o.value(QStringLiteral("logs")).toObject()
                     .value(QStringLiteral("cloud")).toString();
    m_generatedAt = o.value(QStringLiteral("generatedAt")).toString();
    m_version = o.value(QStringLiteral("version")).toString();
    emit snapshotChanged();
}

QString ConsoleBackend::diagnose() const
{
    return QStringLiteral("python=%1\nroot=%2\nexe=%3\ncwd=%4")
        .arg(m_python.isEmpty() ? QStringLiteral("(未找到)") : m_python,
             m_root.isEmpty() ? QStringLiteral("(未找到)") : m_root,
             QCoreApplication::applicationDirPath(),
             QDir::currentPath());
}

void ConsoleBackend::setBusy(bool v)
{
    if (m_busy == v)
        return;
    m_busy = v;
    emit busyChanged();
}

void ConsoleBackend::setError(const QString &e)
{
    if (m_lastError == e)
        return;
    m_lastError = e;
    emit lastErrorChanged();
}
