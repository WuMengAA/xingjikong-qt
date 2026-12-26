#include "ChartData.h"

#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <algorithm>
#include <cmath>

static double easeInOut(double t)
{
    t = std::clamp(t, 0.0, 1.0);
    return t < 0.5 ? 2.0 * t * t : 1.0 - std::pow(-2.0 * t + 2.0, 2.0) / 2.0;
}

static void interpKeys(const QVector<LineKey> &keys, double t,
                       double &x, double &y, double &rotDeg, double &speed)
{
    const LineKey &a = keys.first();
    const LineKey &b = keys.last();
    if (t <= a.t) {
        x = a.x; y = a.y; rotDeg = a.rotDeg; speed = a.speed;
        return;
    }
    for (int i = 0; i + 1 < keys.size(); ++i) {
        const LineKey &k0 = keys[i];
        const LineKey &k1 = keys[i + 1];
        if (t >= k0.t && t <= k1.t) {
            const double u = easeInOut((t - k0.t) / std::max(1e-4, k1.t - k0.t));
            x = k0.x + (k1.x - k0.x) * u;
            y = k0.y + (k1.y - k0.y) * u;
            rotDeg = k0.rotDeg + (k1.rotDeg - k0.rotDeg) * u;
            speed = k0.speed + (k1.speed - k0.speed) * u;
            return;
        }
    }
    x = b.x; y = b.y; rotDeg = b.rotDeg; speed = b.speed;
}

static QVector<LineKey> parseLineKeys(const QJsonValue &value)
{
    QVector<LineKey> out;
    for (const QJsonValue &v : value.toArray()) {
        const QJsonArray a = v.toArray();
        if (a.size() < 5) continue;
        out.append({a[0].toDouble(), a[1].toDouble(), a[2].toDouble(), a[3].toDouble(), a[4].toDouble()});
    }
    return out;
}

static QVector<ChartNote> parseNotes(const QJsonArray &arr)
{
    QVector<ChartNote> out;
    out.reserve(arr.size());
    for (const QJsonValue &v : arr) {
        const QJsonObject o = v.toObject();
        ChartNote n;
        n.t = o.value(QStringLiteral("t")).toDouble();
        n.lane = std::clamp(o.value(QStringLiteral("lane")).toInt(), 0, 3);
        n.type = o.value(QStringLiteral("type")).toString(QStringLiteral("tap"));
        n.dur = o.value(QStringLiteral("dur")).toDouble(0.0);
        n.id = o.value(QStringLiteral("id")).toInt();
        out.append(n);
    }
    std::stable_sort(out.begin(), out.end(), [](const ChartNote &a, const ChartNote &b) {
        if (std::abs(a.t - b.t) > 1e-9) return a.t < b.t;
        return a.lane < b.lane;
    });
    return out;
}

bool ChartData::load(const QString &path, QString *err)
{
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly)) {
        if (err) *err = QStringLiteral("cannot open chart: ") + path;
        return false;
    }
    QJsonParseError pe{};
    const QJsonDocument doc = QJsonDocument::fromJson(f.readAll(), &pe);
    if (pe.error != QJsonParseError::NoError || !doc.isObject()) {
        if (err) *err = QStringLiteral("bad chart json: ") + pe.errorString();
        return false;
    }
    const QJsonObject o = doc.object();
    title = o.value(QStringLiteral("title")).toString(QStringLiteral("大地の閾を探して"));
    subtitle = o.value(QStringLiteral("subtitle")).toString(QStringLiteral("-Looking for Edge of Ground-"));
    bpm = o.value(QStringLiteral("bpm")).toDouble(174.0);
    duration = o.value(QStringLiteral("duration")).toDouble(113.7778);
    beat = o.value(QStringLiteral("beat")).toDouble(60.0 / bpm);
    phase = o.value(QStringLiteral("phase")).toDouble(0.0);
    hardNotes = parseNotes(o.value(QStringLiteral("notes")).toArray());
    standardNotes = parseNotes(o.value(QStringLiteral("notesStandard")).toArray());
    sections.clear();
    for (const QJsonValue &v : o.value(QStringLiteral("sections")).toArray()) {
        const QJsonObject so = v.toObject();
        sections.append({so.value(QStringLiteral("start")).toDouble(), so.value(QStringLiteral("name")).toString()});
    }
    lineKeys = parseLineKeys(o.value(QStringLiteral("lineKeys")));
    if (lineKeys.isEmpty()) lineKeys.append({0.0, 640.0, 520.0, 0.0, 1.0});
    laneKeys.clear();
    const QJsonArray lka = o.value(QStringLiteral("laneKeys")).toArray();
    for (int i = 0; i < 4 && i < lka.size(); ++i) {
        laneKeys.append(parseLineKeys(lka[i]));
    }
    laneKeys.resize(4);
    // 导入曲目允许只写一份谱（notes 或 notesStandard），另一档自动复用。
    if (hardNotes.isEmpty()) hardNotes = standardNotes;
    if (standardNotes.isEmpty()) standardNotes = hardNotes;
    return !standardNotes.isEmpty();
}

const QVector<ChartNote> &ChartData::notesFor(const QString &diff) const
{
    return diff == QStringLiteral("hard") ? hardNotes : standardNotes;
}

void ChartData::poseAt(double t, double &x, double &y, double &rotDeg, double &speed) const
{
    interpKeys(lineKeys, t, x, y, rotDeg, speed);
}

double ChartData::laneOffset(int lane)
{
    static const double xs[4] = {-1.5, -0.5, 0.5, 1.5};
    return xs[((lane % 4) + 4) % 4] * 86.0;
}

void ChartData::poseAtLane(double t, int lane, double &x, double &y, double &rotDeg, double &speed) const
{
    lane = ((lane % 4) + 4) % 4;
    if (lane < laneKeys.size() && !laneKeys[lane].isEmpty()) {
        interpKeys(laneKeys[lane], t, x, y, rotDeg, speed);
        return;
    }
    poseAt(t, x, y, rotDeg, speed);
    const double rad = rotDeg * M_PI / 180.0;
    const double off = laneOffset(lane);
    x += std::cos(rad) * off;
    y += std::sin(rad) * off;
}

QString ChartData::sectionName(double t) const
{
    QString name = sections.isEmpty() ? QStringLiteral("VERSE 01") : sections.first().name;
    for (const ChartSection &s : sections) {
        if (t >= s.start) name = s.name;
    }
    return name;
}

double ChartData::sectionEnergy(double t) const
{
    const QString s = sectionName(t);
    if (s == QStringLiteral("FINAL CHORUS")) return 1.0;
    if (s == QStringLiteral("CHORUS 01")) return 0.86;
    if (s == QStringLiteral("BUILD")) return 0.7 + 0.3 * std::clamp((t - 66.53) / 2.76, 0.0, 1.0);
    if (s == QStringLiteral("BRIDGE")) return 0.32;
    if (s == QStringLiteral("FINALE")) return 0.5;
    if (s == QStringLiteral("VERSE 02")) return 0.52;
    if (s == QStringLiteral("VERSE 01")) return 0.46;
    return 0.4;
}