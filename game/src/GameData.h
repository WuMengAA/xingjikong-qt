#pragma once

#include <QDir>
#include <QStandardPaths>
#include <QString>

// 运行时数据目录：默认 %LOCALAPPDATA%/Stelarith/plugins/game（规范见 .xjk 插件包规范），
// CLI --data-dir=<dir> 可重定向（自检/截图用隔离数据，不碰用户真实排行榜）。
namespace GameData {

inline QString &overrideRef()
{
    static QString dir;
    return dir;
}

inline void setOverrideDir(const QString &dir) { overrideRef() = dir; }

inline QString dir()
{
    QString base = overrideRef();
    if (base.isEmpty()) {
        const QString local = qEnvironmentVariable("LOCALAPPDATA");
        if (!local.isEmpty())
            base = QDir(local).filePath(QStringLiteral("Stelarith/plugins/game"));
        else
            base = QDir(QStandardPaths::writableLocation(QStandardPaths::AppDataLocation)).filePath(QStringLiteral("data"));
    }
    QDir().mkpath(base);
    return QDir(base).absolutePath();
}

inline QString file(const QString &name) { return QDir(dir()).filePath(name); }

} // namespace GameData