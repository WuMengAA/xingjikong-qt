// 桌面控制台入口。只做装配：起引擎、注入 backend、载入 Main.qml。
//
// 为什么没有业务代码：这个程序的全部判断都在 Python 侧（supercloud/*.py），
// 本进程只负责「把 snapshot 的 JSON 画出来」和「把点击翻译成一次 CLI 调用」。
// 把判断搬进 C++ 会立刻产生第二套真源 —— 而 CLI 与网页控制台已经共用第一套。
#include <QGuiApplication>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QFont>
#include <QTimer>
#include <QDebug>
#include <QFile>
#include <QTextStream>
#include <QDateTime>
#include <QDir>
#include <QCoreApplication>

#include "ConsoleBackend.h"

// 离屏自检专用：Qt 的 qWarning/qCritical 在 Windows 上不一定能穿过 DSH 的管道，
// 所以把消息同时写进文件。生产不设 STE_CONSOLE_LOG，这个函数什么也不做。
static void installLogFile()
{
    const QByteArray path = qgetenv("STE_CONSOLE_LOG");
    if (path.isEmpty())
        return;
    qInstallMessageHandler([](QtMsgType type, const QMessageLogContext &ctx, const QString &msg) {
        static QFile f(QString::fromUtf8(qgetenv("STE_CONSOLE_LOG")));
        if (!f.isOpen())
            (void)f.open(QIODevice::WriteOnly | QIODevice::Append | QIODevice::Text);
        QTextStream out(&f);
        out << QDateTime::currentDateTime().toString("HH:mm:ss") << " "
            << (type == QtCriticalMsg ? "CRIT " : type == QtWarningMsg ? "WARN " : "INFO ")
            << msg;
        if (ctx.line > 0)
            out << " @" << ctx.file << ":" << ctx.line;
        out << "\n";
        out.flush();
        fprintf(stderr, "%s\n", qPrintable(msg));
    });
}

int main(int argc, char *argv[])
{
    installLogFile();

    QGuiApplication app(argc, argv);
    app.setApplicationName(QStringLiteral("星集控 · 超级云端"));
    app.setOrganizationName(QStringLiteral("Stelarith"));

    // 随包自带的 Qt 运行时（desktop/ 目录）与插件都摊在 exe 同目录。
    // 不显式 addLibraryPath 的话，ArcIcon 的 data:image/svg+xml 解不出来，
    // 症状是满屏 "Unsupported image format" 且图标全空（真 GUI 实测抓到）。
    const QString exeDir = QCoreApplication::applicationDirPath();
    QCoreApplication::addLibraryPath(exeDir);

    // 把 QML_IMPORT_PATH 指到包内那份，免得目标机装了另一套 Qt 时加载错版本模块。
    const QString bundledQml = exeDir + QStringLiteral("/qml");
    if (QDir(bundledQml).exists()) {
        const QString cur = QString::fromUtf8(qgetenv("QML_IMPORT_PATH"));
        const QString joined = bundledQml + (cur.isEmpty() ? QString() : QStringLiteral(";") + cur);
        qputenv("QML_IMPORT_PATH", joined.toUtf8());
        qputenv("QML2_IMPORT_PATH", joined.toUtf8());
    }

    // 字体：Qt 6 在 Windows 上默认的 "Sans Serif" 会走 GDI 回退，中文发虚。
    QFont f(QStringLiteral("Microsoft YaHei"));
    f.setPointSize(9);
    f.setHintingPreference(QFont::PreferNoHinting);
    app.setFont(f);

    ConsoleBackend backend;

    QQmlApplicationEngine engine;
    engine.rootContext()->setContextProperty(QStringLiteral("Backend"), &backend);
    engine.load(QUrl(QStringLiteral("qrc:/Main.qml")));
    if (engine.rootObjects().isEmpty()) {
        qCritical() << "QML 加载失败：rootObjects 为空";
        return 1;
    }

    // 离屏自检用：设了 STE_CONSOLE_SELFTEST_MS 就在 N 毫秒后自动退出。
    // 生产不设这个变量，窗口一直活到用户关。这样门禁能拿到确定性的 exit code，
    // 不用靠「超时没死」来猜 QML 有没有加载成功。
    const QByteArray st = qgetenv("STE_CONSOLE_SELFTEST_MS");
    if (!st.isEmpty()) {
        QObject *root = engine.rootObjects().first();
        qInfo() << "SELFTEST rootObjects=" << engine.rootObjects().size();

        // ★ 逐页自检：QML 的组件只有被 Loader 实例化时才会真正解析。
        //    只验首页会让「某个页面里写错一个属性」一路混到用户点开才炸。
        //    这里每 250ms 切一个 section，把 8 个页面全部实例化一遍，
        //    任何一页的运行时错误都会落进日志。
        const QStringList sections = { "overview", "setup", "enroll", "doctor",
                                       "logs", "network", "tokens", "backup", "arc" };
        auto *idx = new int(0);
        auto *cyc = new QTimer(&app);
        QObject::connect(cyc, &QTimer::timeout, &app, [root, sections, idx]() {
            if (*idx < sections.size()) {
                const QString s = sections.at(*idx);
                root->setProperty("section", s);
                qInfo() << "SELFTEST_SECTION" << s;
                (*idx)++;
            }
        });
        cyc->start(250);

        QTimer::singleShot(st.toInt(), &app, [&app, cyc]() {
            cyc->stop();
            qInfo() << "SELFTEST_QUIT";
            app.quit();
        });
    }
    return app.exec();
}
