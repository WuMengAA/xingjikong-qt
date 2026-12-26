#include "AppSettings.h"
#include "GameData.h"
#include "MainWindow.h"

#include "ElaApplication.h"
#include "ElaTheme.h"

#include <QApplication>
#include <QCoreApplication>
#include <QDebug>
#include <QDir>
#include <QFileInfo>
#include <QIcon>

static QString findAsset(const QString &rel)
{
    const QString appDir = QCoreApplication::applicationDirPath();
    for (const QString &prefix : {QStringLiteral("/"), QStringLiteral("/../")}) {
        const QString p = QDir::cleanPath(appDir + prefix + rel);
        if (QFileInfo::exists(p)) return p;
    }
    return QString();
}

static CliOptions parseArgs(const QStringList &args)
{
    CliOptions o;
    for (const QString &a : args) {
        if (a.startsWith(QStringLiteral("--test="))) o.testMode = a.mid(7).trimmed();
        else if (a.startsWith(QStringLiteral("--diff="))) { o.diff = a.mid(7).trimmed(); o.haveDiff = true; }
        else if (a.startsWith(QStringLiteral("--out="))) o.outPath = a.mid(6);
        else if (a.startsWith(QStringLiteral("--shot="))) o.shot = a.mid(7).trimmed();
        else if (a.startsWith(QStringLiteral("--shot-path="))) o.shotPath = a.mid(12);
        else if (a.startsWith(QStringLiteral("--seek="))) { o.seek = a.mid(7).toDouble(); o.haveSeek = true; }
        else if (a.startsWith(QStringLiteral("--manifest="))) o.manifestPath = a.mid(11);
        else if (a.startsWith(QStringLiteral("--song="))) o.songId = a.mid(7).trimmed();
        else if (a.startsWith(QStringLiteral("--data-dir="))) o.dataDir = a.mid(11).trimmed();
        else if (a.startsWith(QStringLiteral("--timescale="))) { o.timeScale = a.mid(12).toDouble(); if (o.timeScale < 1.0) o.timeScale = 1.0; }
        else if (a == QStringLiteral("--auto")) o.autoPlay = true;
        else if (a == QStringLiteral("--record")) o.record = true;
    }
    return o;
}

int main(int argc, char *argv[])
{
    QApplication app(argc, argv);
    QCoreApplication::setOrganizationName(QStringLiteral("Stelarith"));
    QCoreApplication::setApplicationName(QStringLiteral("EndfieldRhythm"));
    QCoreApplication::setApplicationVersion(QStringLiteral("1.2.7"));

    eApp->init();
    eTheme->setThemeMode(ElaThemeType::Light);

    const CliOptions cli = parseArgs(QCoreApplication::arguments());
    // --data-dir 必须在任何数据读写（排行榜 / 曲库 / 同步队列）之前生效。
    if (!cli.dataDir.isEmpty()) GameData::setOverrideDir(cli.dataDir);
    qInfo().noquote() << "[boot] data dir =" << GameData::dir();

    GameSettings settings;
    loadGameSettings(settings);
    if (cli.haveDiff) settings.diff = cli.diff == QStringLiteral("hard") ? QStringLiteral("hard") : QStringLiteral("standard");
    if (cli.autoPlay) settings.autoPlay = true;

    const QString chartPath = findAsset(QStringLiteral("assets/chart.json"));
    if (chartPath.isEmpty()) qWarning().noquote() << "[boot] builtin assets/chart.json not found; library will show placeholder";

    MainWindow win(settings, cli);
    const QString poster = findAsset(QStringLiteral("assets/poster.jpg"));
    if (!poster.isEmpty()) win.setWindowIcon(QIcon(poster));
    win.show();
    qInfo().noquote() << "[boot] EndfieldRhythm 1.2.7 chart=" << chartPath;
    return app.exec();
}