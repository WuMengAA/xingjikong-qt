#include "SongCatalog.h"

#include "ChartData.h"
#include "GameData.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonDocument>
#include <QJsonObject>
#include <QRegularExpression>

namespace {
QString findFirst(const QString &dir, const QStringList &names)
{
    for (const QString &n : names) {
        const QString p = QDir(dir).filePath(n);
        if (QFileInfo::exists(p)) return p;
    }
    return QString();
}

QString findExt(const QString &dir, const QStringList &bases, const QStringList &exts)
{
    for (const QString &b : bases) {
        for (const QString &e : exts) {
            const QString p = QDir(dir).filePath(b + QLatin1Char('.') + e);
            if (QFileInfo::exists(p)) return p;
        }
    }
    return QString();
}

QString sanitizeId(const QString &raw)
{
    QString s = raw.trimmed().toLower();
    s.replace(QRegularExpression(QStringLiteral("[^a-z0-9_]+")), QStringLiteral("_"));
    while (s.startsWith(QLatin1Char('_')) || s.endsWith(QLatin1Char('_'))) {
        if (s.startsWith(QLatin1Char('_'))) s.remove(0, 1);
        if (s.endsWith(QLatin1Char('_'))) s.chop(1);
    }
    if (s.isEmpty()) s = QStringLiteral("custom_song");
    if (s.size() > 32) s = s.left(32);
    return s;
}

QString resolveInDir(const QString &dir, const QString &rel)
{
    if (rel.isEmpty()) return QString();
    const QString clean = QDir(dir).cleanPath(rel);
    if (!QFileInfo::exists(clean)) return QString();
    return clean;
}
} // namespace

SongCatalog::SongCatalog(const QString &builtinChart, const QString &builtinPoster, const QString &builtinMv)
    : m_builtinChart(builtinChart), m_builtinPoster(builtinPoster), m_builtinMv(builtinMv)
{
}

QString SongCatalog::songsDir()
{
    return QDir(GameData::dir()).filePath(QStringLiteral("songs"));
}

QString SongCatalog::builtinId() const
{
    return m_songs.isEmpty() ? QString() : m_songs.first().id;
}

void SongCatalog::rescan()
{
    m_songs.clear();
    // 内置曲永远排在第一位（即使 assets 缺失也占位，让 UI 有明确提示）。
    SongEntry b;
    b.id = QStringLiteral("xiehehao");
    b.source = QStringLiteral("builtin");
    b.builtin = true;
    b.chartPath = m_builtinChart;
    b.posterPath = QFileInfo::exists(m_builtinPoster) ? m_builtinPoster : QString();
    b.mvPath = QFileInfo::exists(m_builtinMv) ? m_builtinMv : QString();
    b.title = QStringLiteral("协和号");
    b.subtitle = QStringLiteral("在出发前到达");
    b.artist = QStringLiteral("MV 联动曲目");
    ChartData c;
    if (!m_builtinChart.isEmpty() && c.load(m_builtinChart)) {
        b.title = c.title;
        b.subtitle = c.subtitle;
        b.bpm = c.bpm;
        b.duration = c.duration;
        b.standardCount = c.standardNotes.size();
        b.hardCount = c.hardNotes.size();
    } else {
        b.chartPath.clear();
    }
    m_songs.append(b);

    QDir root(songsDir());
    if (root.exists()) {
        const QStringList dirs = root.entryList(QDir::Dirs | QDir::NoDotAndDotDot, QDir::Name);
        for (const QString &d : dirs) {
            const SongEntry e = loadCustomDir(root.filePath(d));
            if (!e.chartPath.isEmpty()) m_songs.append(e);
        }
    }
}

const SongEntry *SongCatalog::find(const QString &id) const
{
    for (const SongEntry &e : m_songs) {
        if (e.id == id) return &e;
    }
    return nullptr;
}

SongEntry SongCatalog::loadCustomDir(const QString &dir) const
{
    SongEntry e;
    e.dir = dir;
    e.source = QStringLiteral("custom");
    e.builtin = false;
    e.id = QFileInfo(dir).fileName();
    e.chartPath = QDir(dir).filePath(QStringLiteral("chart.json"));
    if (!QFileInfo::exists(e.chartPath)) {
        e.chartPath.clear();
        return e;
    }
    // song.json（导入时写入的元数据）优先；缺字段回落到 chart.json。
    QJsonObject meta;
    QFile mf(QDir(dir).filePath(QStringLiteral("song.json")));
    if (mf.open(QIODevice::ReadOnly)) meta = QJsonDocument::fromJson(mf.readAll()).object();
    ChartData c;
    QString err;
    if (!c.load(e.chartPath, &err)) {
        e.chartPath.clear();
        return e;
    }
    e.title = meta.value(QStringLiteral("title")).toString(c.title);
    e.subtitle = meta.value(QStringLiteral("subtitle")).toString(c.subtitle);
    e.artist = meta.value(QStringLiteral("artist")).toString(QStringLiteral("导入曲目"));
    e.bpm = meta.value(QStringLiteral("bpm")).toDouble(c.bpm);
    e.duration = meta.value(QStringLiteral("duration")).toDouble(c.duration);
    e.standardCount = c.standardNotes.size();
    e.hardCount = c.hardNotes.size();
    e.posterPath = resolveInDir(dir, meta.value(QStringLiteral("poster")).toString());
    if (e.posterPath.isEmpty())
        e.posterPath = findExt(dir, {QStringLiteral("poster"), QStringLiteral("cover")},
                               {QStringLiteral("jpg"), QStringLiteral("jpeg"), QStringLiteral("png")});
    e.mvPath = resolveInDir(dir, meta.value(QStringLiteral("mv")).toString());
    if (e.mvPath.isEmpty())
        e.mvPath = findFirst(dir, {QStringLiteral("mv.mp4"), QStringLiteral("video.mp4"), QStringLiteral("mv_av.mp4")});
    return e;
}

bool SongCatalog::importFolder(const QString &folder, QString *err, QString *newId)
{
    const QDir src(folder);
    if (!src.exists()) {
        if (err) *err = QStringLiteral("文件夹不存在");
        return false;
    }
    const QString chart = src.filePath(QStringLiteral("chart.json"));
    if (!QFileInfo::exists(chart)) {
        if (err) *err = QStringLiteral("文件夹里缺 chart.json（谱面）");
        return false;
    }
    ChartData probe;
    QString loadErr;
    if (!probe.load(chart, &loadErr)) {
        if (err) *err = QStringLiteral("谱面无法解析：") + loadErr;
        return false;
    }
    QString id = sanitizeId(src.dirName());
    if (id == QStringLiteral("xiehehao")) id += QStringLiteral("_2");
    const QString dest = QDir(songsDir()).filePath(id);
    if (QFileInfo::exists(dest)) {
        if (err) *err = QStringLiteral("曲库已有同名歌曲（%1），请先改名或移出旧曲").arg(id);
        return false;
    }
    QDir().mkpath(dest);
    auto fail = [&](const QString &why) {
        QDir(dest).removeRecursively();
        if (err) *err = why;
        return false;
    };
    if (!QFile::copy(chart, QDir(dest).filePath(QStringLiteral("chart.json"))))
        return fail(QStringLiteral("复制 chart.json 失败"));

    QJsonObject meta;
    QFile mf(src.filePath(QStringLiteral("song.json")));
    if (mf.open(QIODevice::ReadOnly)) meta = QJsonDocument::fromJson(mf.readAll()).object();
    meta.insert(QStringLiteral("id"), id);
    meta.insert(QStringLiteral("title"), meta.value(QStringLiteral("title")).toString(probe.title));
    meta.insert(QStringLiteral("subtitle"), meta.value(QStringLiteral("subtitle")).toString(probe.subtitle));
    meta.insert(QStringLiteral("artist"), meta.value(QStringLiteral("artist")).toString(QStringLiteral("导入曲目")));
    meta.insert(QStringLiteral("bpm"), meta.value(QStringLiteral("bpm")).toDouble(probe.bpm));
    meta.insert(QStringLiteral("duration"), meta.value(QStringLiteral("duration")).toDouble(probe.duration));

    const QString posterSrc = findExt(folder, {QStringLiteral("poster"), QStringLiteral("cover")},
                                      {QStringLiteral("jpg"), QStringLiteral("jpeg"), QStringLiteral("png")});
    if (!posterSrc.isEmpty()) {
        const QString name = QFileInfo(posterSrc).fileName();
        if (QFile::copy(posterSrc, QDir(dest).filePath(name)))
            meta.insert(QStringLiteral("poster"), name);
    }
    const QString mvSrc = findFirst(folder, {QStringLiteral("mv.mp4"), QStringLiteral("video.mp4"), QStringLiteral("mv_av.mp4")});
    if (!mvSrc.isEmpty()) {
        const QString name = QFileInfo(mvSrc).fileName();
        if (QFile::copy(mvSrc, QDir(dest).filePath(name)))
            meta.insert(QStringLiteral("mv"), name);
    }
    QFile out(QDir(dest).filePath(QStringLiteral("song.json")));
    if (out.open(QIODevice::WriteOnly | QIODevice::Truncate))
        out.write(QJsonDocument(meta).toJson(QJsonDocument::Indented));
    else
        return fail(QStringLiteral("写入 song.json 失败"));

    if (newId) *newId = id;
    rescan();
    return true;
}

bool SongCatalog::removeCustom(const QString &id, QString *err)
{
    const SongEntry *e = find(id);
    if (!e || e->builtin) {
        if (err) *err = QStringLiteral("内置曲目不可移出曲库");
        return false;
    }
    if (!QDir(e->dir).removeRecursively()) {
        if (err) *err = QStringLiteral("移出曲库失败（文件被占用？）");
        return false;
    }
    rescan();
    return true;
}