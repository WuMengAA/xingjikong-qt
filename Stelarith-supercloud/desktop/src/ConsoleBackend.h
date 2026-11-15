// 桌面控制台与 Python 侧的唯一桥梁。
//
// 三件事，别的一概不做：
//   1. 跑 `supercloud.py snapshot` 并把 JSON 交给 QML；
//   2. 把点击翻译成一次 CLI 调用（config-apply / tokens-regen / act / …）；
//   3. 告诉 QML 去哪里找 Python（打包后是包内的 runtime/python）。
//
// ★ 为什么全异步：第一版用 waitForFinished 同步等子进程，直接把 GUI 线程卡住。
//   云端重启要十几秒，那十几秒里窗口是"未响应"的白板 —— 正是 §10.9 禁止的。
//   现在所有子进程由 QProcess 信号驱动，命令进队列单飞执行，UI 全程可交互。
//
// 为什么用 QProcess 而不是把 Python 嵌进来：嵌 CPython 要链 libpython，
// 目标机没装 MSVC 运行库时会直接起不来；"起一个子进程读 stdout"零依赖。
#pragma once

#include <QObject>
#include <QString>
#include <QStringList>
#include <QVariantList>
#include <QVariantMap>
#include <QQueue>
#include <QByteArray>

class QProcess;
class QTimer;

class ConsoleBackend : public QObject
{
    Q_OBJECT

    Q_PROPERTY(QString pythonPath READ pythonPath CONSTANT)
    Q_PROPERTY(QString rootPath READ rootPath NOTIFY snapshotChanged)
    Q_PROPERTY(bool busy READ busy NOTIFY busyChanged)
    Q_PROPERTY(QString lastError READ lastError NOTIFY lastErrorChanged)

    // 快照拆成具名属性：QML 拿一个巨型 QVariantMap 再逐层取键，
    // 拼错键名不会报错、只会静默显示空白；拆开后写错在加载期就能发现。
    Q_PROPERTY(QVariantMap site READ site NOTIFY snapshotChanged)
    Q_PROPERTY(QVariantMap network READ network NOTIFY snapshotChanged)
    Q_PROPERTY(QVariantMap tls READ tls NOTIFY snapshotChanged)
    Q_PROPERTY(QVariantMap relay READ relay NOTIFY snapshotChanged)
    Q_PROPERTY(QVariantMap backup READ backup NOTIFY snapshotChanged)
    Q_PROPERTY(QVariantMap consoleCfg READ consoleCfg NOTIFY snapshotChanged)
    Q_PROPERTY(QVariantMap cloud READ cloud NOTIFY snapshotChanged)
    Q_PROPERTY(QVariantMap probe READ probe NOTIFY snapshotChanged)
    Q_PROPERTY(QVariantMap doctor READ doctor NOTIFY snapshotChanged)
    Q_PROPERTY(QVariantMap setup READ setup NOTIFY snapshotChanged)
    Q_PROPERTY(QVariantMap tokens READ tokens NOTIFY snapshotChanged)
    Q_PROPERTY(QVariantList enrollItems READ enrollItems NOTIFY snapshotChanged)
    Q_PROPERTY(QVariantMap enrollSummary READ enrollSummary NOTIFY snapshotChanged)
    Q_PROPERTY(QVariantList backupItems READ backupItems NOTIFY snapshotChanged)
    Q_PROPERTY(QString cloudLog READ cloudLog NOTIFY snapshotChanged)
    Q_PROPERTY(QString generatedAt READ generatedAt NOTIFY snapshotChanged)
    Q_PROPERTY(QString version READ version NOTIFY snapshotChanged)

public:
    explicit ConsoleBackend(QObject *parent = nullptr);
    ~ConsoleBackend() override;

    QString pythonPath() const { return m_python; }
    QString rootPath() const { return m_root; }
    bool busy() const { return m_busy; }
    QString lastError() const { return m_lastError; }

    QVariantMap site() const { return m_site; }
    QVariantMap network() const { return m_network; }
    QVariantMap tls() const { return m_tls; }
    QVariantMap relay() const { return m_relay; }
    QVariantMap backup() const { return m_backup; }
    QVariantMap consoleCfg() const { return m_console; }
    QVariantMap cloud() const { return m_cloud; }
    QVariantMap probe() const { return m_probe; }
    QVariantMap doctor() const { return m_doctor; }
    QVariantMap setup() const { return m_setup; }
    QVariantMap tokens() const { return m_tokens; }
    QVariantList enrollItems() const { return m_enrollItems; }
    QVariantMap enrollSummary() const { return m_enrollSummary; }
    QVariantList backupItems() const { return m_backupItems; }
    QString cloudLog() const { return m_cloudLog; }
    QString generatedAt() const { return m_generatedAt; }
    QString version() const { return m_version; }

public slots:
    void refresh();
    void act(const QString &op);                       // start / stop / restart / backup
    void applySetup(const QString &site, const QString &school, const QString &base,
                    const QString &bindHost, int bindPort, int consolePort);

    /** 保存任意配置分组：patch 是 {"network":{...},"tls":{...}} 之类，走 stdin 传 JSON。
     *  用 stdin 而不是命令行参数，是为了避开 shell 引号/反斜杠转义（这条踩过两次）。 */
    void applyConfig(const QVariantMap &patch);

    /** 重新生成四把令牌。后果很重，QML 侧要求手打确认词。 */
    void regenTokens();

    /** 签发凭证：异步，结果通过 enrollIssued(code) 回给界面。 */
    void enrollIssue(const QString &label, const QString &kind, int uses, int ttl);
    void enrollRevoke(const QString &id);

    Q_INVOKABLE QString diagnose() const;

signals:
    void snapshotChanged();
    void busyChanged();
    void lastErrorChanged();
    void actionDone(const QString &op, bool ok, const QString &message);
    void enrollIssued(const QString &code);
    void configApplied(bool ok, const QString &message);
    void tokensRegenerated(bool ok, const QString &message);
    /** 通用提示：让 QML 弹 toast，不用为每个动作各接一个信号 */
    void operationDone(const QString &kind, bool ok, const QString &message);

private:
    enum Kind { Refresh, Act, SetupApply, ConfigApply, TokensRegen,
                EnrollIssue, EnrollRevoke };
    struct Command {
        Kind kind = Refresh;
        QStringList args;
        int timeoutMs = 30000;
        QString op;            // act 的动作名
        QByteArray stdinData;  // config-apply 用
    };

    void enqueue(const Command &c);
    void startNext();
    void onFinished(int exitCode, int exitStatus);
    void onProcError();
    void onTimeout();
    void finishCommand(bool ok);
    void applySnapshot(const QByteArray &raw);
    void setBusy(bool v);
    void setError(const QString &e);
    void updateBusy();
    QString findRoot() const;
    QString findPython(const QString &root) const;

    QString m_python;
    QString m_root;
    bool m_busy = false;
    QString m_lastError;

    QProcess *m_proc = nullptr;
    QTimer *m_timeout = nullptr;
    QQueue<Command> m_queue;
    Command m_current;
    QByteArray m_stdout;
    QByteArray m_stderr;
    bool m_running = false;
    bool m_finished = false;   // 防 finished 与 errorOccurred 重复收尾

    QVariantMap m_site;
    QVariantMap m_network;
    QVariantMap m_tls;
    QVariantMap m_relay;
    QVariantMap m_backup;
    QVariantMap m_console;
    QVariantMap m_cloud;
    QVariantMap m_probe;
    QVariantMap m_doctor;
    QVariantMap m_setup;
    QVariantMap m_tokens;
    QVariantList m_enrollItems;
    QVariantMap m_enrollSummary;
    QVariantList m_backupItems;
    QString m_cloudLog;
    QString m_generatedAt;
    QString m_version;
};
