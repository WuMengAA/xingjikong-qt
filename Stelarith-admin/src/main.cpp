#include <QGuiApplication>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickStyle>
#include <QQuickWindow>
#include <QCommandLineParser>
#include <QImage>
#include <QTimer>
#include <QDebug>
#include <QUrl>

#include "AdminBridge.h"

// 新管理端（工程名 / CMake target / exe / 主窗口统一 admin —— 用户 m07138 裁决）。
// 唯一设计语言：third_party/qtshadcn（md3 废弃必删）。
//
// 为什么必须 QQuickStyle::setStyle("Basic")：qtshadcn 组件自绘 contentItem/background，
// native style（尤其 macOS）会拒绝自定义；Basic 是无预置皮肤的最小风格，视觉完全由
// QtShadcn token 决定。这行必须在 QGuiApplication 构造之后、engine.load 之前。
//
// 隔离验收（用户 m07543 裁决）：新 admin 连 8855 + 模拟被控端假设备，不碰生产、不切流。
// 提供命令行覆盖：--url / --token / --page / --screenshot / --output。
int main(int argc, char *argv[])
{
    QGuiApplication app(argc, argv);
    QGuiApplication::setApplicationName(QStringLiteral("admin"));
    QGuiApplication::setApplicationVersion(QStringLiteral("0.1.0"));
    QQuickStyle::setStyle(QStringLiteral("Basic"));

    QCommandLineParser parser;
    parser.setApplicationDescription(QStringLiteral("星集控 · 管理端（admin）"));
    parser.addHelpOption();
    parser.addVersionOption();
    QCommandLineOption urlOpt(QStringList() << QStringLiteral("url"),
        QStringLiteral("后端 WebSocket 地址（默认 ws://127.0.0.1:8855/ws/admin）"),
        QStringLiteral("url"));
    QCommandLineOption tokenOpt(QStringList() << QStringLiteral("token"),
        QStringLiteral("管理端令牌（默认取 ADMIN_ADMIN_TOKEN / CLOUD_VIEWER_TOKEN 环境变量）"),
        QStringLiteral("token"));
    QCommandLineOption pageOpt(QStringList() << QStringLiteral("page"),
        QStringLiteral("启动页 id（overview/control/notify/media/plan/settings）"),
        QStringLiteral("id"), QStringLiteral("overview"));
    QCommandLineOption shotOpt(QStringList() << QStringLiteral("screenshot"),
        QStringLiteral("离屏截图到指定 PNG 后退出（隔离验收用）"), QStringLiteral("path"));
    QCommandLineOption delayOpt(QStringList() << QStringLiteral("delay"),
        QStringLiteral("截图前等待毫秒"), QStringLiteral("ms"), QStringLiteral("1200"));
    QCommandLineOption darkOpt(QStringList() << QStringLiteral("dark"),
        QStringLiteral("以深色主题启动（仅覆盖本次启动，默认仍是浅色；隔离验收用）"));
    parser.addOption(urlOpt);
    parser.addOption(tokenOpt);
    parser.addOption(pageOpt);
    parser.addOption(shotOpt);
    parser.addOption(delayOpt);
    parser.addOption(darkOpt);
    parser.process(app);

    const bool shooting = parser.isSet(shotOpt);
    if (shooting)
        qputenv("QTSHADCN_SCREENSHOT", "1");   // 关 GPU 阴影，offscreen 软件渲染才不空白

    AdminBridge bridge;
    if (parser.isSet(urlOpt))
        bridge.setServerUrl(parser.value(urlOpt));
    if (parser.isSet(tokenOpt))
        bridge.setAdminToken(parser.value(tokenOpt));

    QQmlApplicationEngine engine;
    engine.rootContext()->setContextProperty(QStringLiteral("bridge"), &bridge);
    engine.rootContext()->setContextProperty(QStringLiteral("startPage"),
                                              parser.value(pageOpt));
    engine.rootContext()->setContextProperty(QStringLiteral("screenshotMode"), shooting);
    engine.rootContext()->setContextProperty(QStringLiteral("startDark"), parser.isSet(darkOpt));

    // QtShadcn 是 add_subdirectory 编进来的 QML 模块（URI QtShadcn），
    // QML_IMPORT_PATH 由 CMake 指到 build/third_party/qtshadcn/src。
    engine.loadFromModule("Admin", "AdminMain");
    if (engine.rootObjects().isEmpty())
        return -1;

    // 启动即连（隔离实例，不碰生产 8788）
    bridge.connectToServer();

    QObject *root = engine.rootObjects().first();
    if (shooting) {
        auto *win = qobject_cast<QQuickWindow *>(root);
        if (!win) {
            qWarning() << "root object is not a QQuickWindow";
            return 1;
        }
        const QString out = parser.value(shotOpt);
        const int delay = parser.value(delayOpt).toInt();
        QTimer::singleShot(delay > 0 ? delay : 1200, win, [win, out]() {
            const QImage img = win->grabWindow();
            if (img.isNull() || !img.save(out)) {
                qWarning() << "screenshot failed:" << out;
                QCoreApplication::exit(2);
                return;
            }
            QCoreApplication::exit(0);
        });
    }

    return app.exec();
}
