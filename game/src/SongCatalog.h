#pragma once

#include <QString>
#include <QVector>

struct SongEntry {
    QString id;
    QString title;
    QString subtitle;
    QString artist;
    QString source;       // "builtin" | "custom"
    QString dir;
    QString chartPath;
    QString posterPath;   // 可能为空
    QString mvPath;       // 可能为空
    double bpm = 174.0;
    double duration = 113.78;
    int standardCount = 0;
    int hardCount = 0;
    bool builtin = false;
};

// 曲库：内置曲（assets/chart.json + assets/poster.jpg + data/mv_av.mp4）+
// 用户导入曲（%LOCALAPPDATA%/Stelarith/plugins/game/songs/<id>/，含 song.json + chart.json）。
class SongCatalog
{
public:
    SongCatalog(const QString &builtinChart, const QString &builtinPoster, const QString &builtinMv);

    void rescan();
    const QVector<SongEntry> &songs() const { return m_songs; }
    const SongEntry *find(const QString &id) const;
    QString builtinId() const;
    static QString songsDir();

    // 从文件夹导入：要求含 chart.json；可选 song.json（title/subtitle/artist/bpm/duration）、
    // poster.* / cover.*、mv.mp4 / video.mp4 / mv_av.mp4。复制进曲库目录，失败不留半个目录。
    bool importFolder(const QString &folder, QString *err, QString *newId = nullptr);
    bool removeCustom(const QString &id, QString *err);

private:
    QString m_builtinChart;
    QString m_builtinPoster;
    QString m_builtinMv;
    QVector<SongEntry> m_songs;

    SongEntry loadCustomDir(const QString &dir) const;
};