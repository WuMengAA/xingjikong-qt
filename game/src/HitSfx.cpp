#include "HitSfx.h"

#include <QByteArray>
#include <QCoreApplication>
#include <QDebug>
#include <QDir>
#include <QFile>
#include <QSoundEffect>
#include <QStandardPaths>
#include <QUrl>
#include <QtMath>
#include <algorithm>
#include <cmath>

// v1.2.6：击打音效改为「鼓组」线路，4 种音符各用独立音色，整体由轻到重：
//   TAP  点按   → 鼓边 rim click（最轻，木/金属边击）      synthTap
//   DRAG 滑条   → 鼓刷 brush（细碎沙沙，连续触发不刺耳）    synthDrag
//   FLICK 轻扫  → 轻军鼓 snare tap（脆、带沙响）            synthFlick
//   HOLD 长条   → 起手 中鼓 taiko（最厚重）；中段极轻鼓面点音；收尾 软底鼓 kick
// 每轨按 kLaneScale 做轻微音高区分（同一鼓组，不变成电子音）。

namespace {
constexpr int kSR = 44100;

// 找一个真的能写的缓存目录：系统临时目录 → 应用数据目录 → 程序目录
QString pickSfxDir()
{
    QStringList cands;
    cands << QDir(QDir::tempPath()).filePath(QStringLiteral("stell_endfield_sfx"));
    const QString appData = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation);
    if (!appData.isEmpty()) cands << QDir(appData).filePath(QStringLiteral("sfx"));
    const QString appLocal = QStandardPaths::writableLocation(QStandardPaths::AppLocalDataLocation);
    if (!appLocal.isEmpty()) cands << QDir(appLocal).filePath(QStringLiteral("sfx"));
    cands << QDir(QDir::homePath()).filePath(QStringLiteral(".endfield_rhythm_sfx"));
    if (QCoreApplication::instance()) cands << QDir(QCoreApplication::applicationDirPath()).filePath(QStringLiteral("sfx_cache"));
    for (const QString &c : cands) {
        if (c.isEmpty()) continue;
        if (!QDir().mkpath(c)) continue;
        const QString probe = QDir(c).filePath(QStringLiteral("_write_probe.tmp"));
        bool canWrite = false;
        {
            QFile f(probe);
            if (f.open(QIODevice::WriteOnly)) {
                f.write("ok");
                f.close();
                canWrite = true;
            }
        }
        QFile::remove(probe);
        if (canWrite) return c;
    }
    return cands.isEmpty() ? QDir::currentPath() : cands.last();
}

// 4 轨轻微音高系数（同一鼓组，仅让左右轨听感略有区分）
const double kLaneScale[4] = {0.94, 0.98, 1.02, 1.06};

struct Rng {
    quint32 s = 0x9E3779B9u;
    double next()
    {
        s ^= s << 13; s ^= s >> 17; s ^= s << 5;
        return (static_cast<double>(s & 0xFFFFFFu) / static_cast<double>(0xFFFFFFu)) * 2.0 - 1.0;
    }
};

struct OnePole {
    double y = 0.0, a = 1.0;
    void set(double fc) { a = 1.0 - std::exp(-2.0 * M_PI * fc / kSR); }
    double operator()(double x) { y += a * (x - y); return y; }
};

void writeWav(const QString &path, const QVector<float> &samples)
{
    QByteArray pcm;
    pcm.resize(samples.size() * 2);
    for (int i = 0; i < samples.size(); ++i) {
        const double v = std::clamp(static_cast<double>(samples[i]), -1.0, 1.0);
        const qint16 s = static_cast<qint16>(std::lround(v * 32767.0));
        pcm[2 * i] = static_cast<char>(s & 0xFF);
        pcm[2 * i + 1] = static_cast<char>((s >> 8) & 0xFF);
    }
    QByteArray out;
    out.reserve(44 + pcm.size());
    auto put32 = [&out](quint32 v) { out.append(static_cast<char>(v & 0xFF)).append(static_cast<char>((v >> 8) & 0xFF))
                                        .append(static_cast<char>((v >> 16) & 0xFF)).append(static_cast<char>((v >> 24) & 0xFF)); };
    auto put16 = [&out](quint16 v) { out.append(static_cast<char>(v & 0xFF)).append(static_cast<char>((v >> 8) & 0xFF)); };
    out.append("RIFF");
    put32(36 + static_cast<quint32>(pcm.size()));
    out.append("WAVEfmt ");
    put32(16);
    put16(1);                 // PCM
    put16(1);                 // mono
    put32(kSR);
    put32(kSR * 2);           // byte rate
    put16(2);                 // block align
    put16(16);                // bits
    out.append("data");
    put32(static_cast<quint32>(pcm.size()));
    out.append(pcm);
    QFile f(path);
    if (f.open(QIODevice::WriteOnly)) { f.write(out); f.close(); }
}

void finishFade(QVector<float> &s, double seconds)
{
    const int n = s.size();
    const int f = std::max(8, static_cast<int>(kSR * seconds));
    for (int i = 0; i < f && i < n; ++i) s[n - 1 - i] *= static_cast<float>(i) / f;
}

// ---------------- TAP：鼓边 rim click（最轻）
QVector<float> synthTap(double laneScale, bool good)
{
    const int n = static_cast<int>(kSR * 0.055);
    QVector<float> s(n, 0.0f);
    Rng rng;
    const double f1 = 1900.0 * laneScale * (good ? 0.92 : 1.0);
    const double f2 = 2750.0 * laneScale;
    const double amp = good ? 0.26 : 0.44;
    OnePole hp; hp.set(1200.0);
    for (int i = 0; i < n; ++i) {
        const double t = static_cast<double>(i) / kSR;
        double v = (std::sin(2.0 * M_PI * f1 * t) + 0.7 * std::sin(2.0 * M_PI * f2 * t)) * std::exp(-t / 0.004);
        const double nz = rng.next();
        v += (nz - hp(nz)) * std::exp(-t / 0.0025) * (good ? 0.45 : 0.85);
        s[i] = static_cast<float>(amp * v);
    }
    finishFade(s, 0.003);
    return s;
}

// ---------------- DRAG：鼓刷 brush（细碎，不明显抢戏）
QVector<float> synthDrag(double laneScale)
{
    const int n = static_cast<int>(kSR * 0.11);
    QVector<float> s(n, 0.0f);
    Rng rng;
    OnePole hi; hi.set(5200.0 * laneScale);
    OnePole lo; lo.set(1800.0 * laneScale);
    for (int i = 0; i < n; ++i) {
        const double t = static_cast<double>(i) / kSR;
        const double nz = rng.next();
        const double att = std::min(1.0, t / 0.006);
        const double brushed = (hi(nz) - lo(nz)) * att * std::exp(-t / 0.040);
        const double body = 0.15 * std::sin(2.0 * M_PI * 210.0 * laneScale * t) * std::exp(-t / 0.02);
        s[i] = static_cast<float>(0.36 * (brushed * 1.6 + body));
    }
    finishFade(s, 0.004);
    return s;
}

// ---------------- FLICK：轻军鼓 snare tap
QVector<float> synthFlick(double laneScale)
{
    const int n = static_cast<int>(kSR * 0.12);
    QVector<float> s(n, 0.0f);
    Rng rng;
    OnePole hi; hi.set(6500.0 * laneScale);
    OnePole lo; lo.set(1400.0 * laneScale);
    for (int i = 0; i < n; ++i) {
        const double t = static_cast<double>(i) / kSR;
        const double body = std::sin(2.0 * M_PI * 195.0 * laneScale * t) * std::exp(-t / 0.035) * 0.8
                          + std::sin(2.0 * M_PI * 330.0 * laneScale * t) * std::exp(-t / 0.020) * 0.35;
        const double nz = rng.next();
        const double sn = (hi(nz) - lo(nz)) * std::exp(-t / 0.045) * 1.5;
        s[i] = static_cast<float>(0.44 * (body + sn * 0.9));
    }
    finishFade(s, 0.006);
    return s;
}

// ---------------- HOLD 起手：中鼓 taiko（最厚重）
QVector<float> synthHoldStart(double laneScale)
{
    const int n = static_cast<int>(kSR * 0.17);
    QVector<float> s(n, 0.0f);
    Rng rng;
    OnePole hi; hi.set(2200.0);
    OnePole lo; lo.set(400.0);
    double ph = 0.0;
    for (int i = 0; i < n; ++i) {
        const double t = static_cast<double>(i) / kSR;
        const double f = (155.0 * std::exp(-t / 0.09) + 82.0) * laneScale;
        ph += 2.0 * M_PI * f / kSR;
        double v = std::sin(ph) * std::exp(-t / 0.085) * 0.9
                 + std::sin(2.0 * ph) * std::exp(-t / 0.030) * 0.22;
        const double nz = rng.next();
        v += (hi(nz) - lo(nz)) * std::exp(-t / 0.004) * 1.4;
        s[i] = static_cast<float>(0.50 * v);
    }
    finishFade(s, 0.010);
    return s;
}

// ---------------- HOLD 中段：极轻鼓面点音（不烦人）
QVector<float> synthHoldTick(double laneScale)
{
    const int n = static_cast<int>(kSR * 0.06);
    QVector<float> s(n, 0.0f);
    for (int i = 0; i < n; ++i) {
        const double t = static_cast<double>(i) / kSR;
        const double v = std::sin(2.0 * M_PI * 230.0 * laneScale * t) * std::exp(-t / 0.016)
                       + 0.25 * std::sin(2.0 * M_PI * 460.0 * laneScale * t) * std::exp(-t / 0.008);
        s[i] = static_cast<float>(0.20 * v);
    }
    finishFade(s, 0.005);
    return s;
}

// ---------------- HOLD 收尾：软底鼓 kick
QVector<float> synthHoldEnd(double laneScale)
{
    const int n = static_cast<int>(kSR * 0.14);
    QVector<float> s(n, 0.0f);
    double ph = 0.0;
    for (int i = 0; i < n; ++i) {
        const double t = static_cast<double>(i) / kSR;
        const double f = (110.0 * std::exp(-t / 0.04) + 48.0) * laneScale;
        ph += 2.0 * M_PI * f / kSR;
        const double v = std::sin(ph) * std::exp(-t / 0.06);
        s[i] = static_cast<float>(0.48 * v);
    }
    finishFade(s, 0.010);
    return s;
}

// ---------------- MISS：低闷短音
QVector<float> synthMiss()
{
    const int n = static_cast<int>(kSR * 0.12);
    QVector<float> s(n, 0.0f);
    Rng rng;
    for (int i = 0; i < n; ++i) {
        const double t = static_cast<double>(i) / kSR;
        const double sweep = 150.0 - 70.0 * std::min(1.0, t / 0.05);
        const double v = 0.65 * std::sin(2.0 * M_PI * sweep * t) * std::exp(-t / 0.045)
                       + 0.25 * rng.next() * std::exp(-t / 0.014);
        s[i] = static_cast<float>(0.40 * v);
    }
    finishFade(s, 0.006);
    return s;
}
} // namespace

HitSfx::HitSfx(QObject *parent)
    : QObject(parent)
{
    m_dir = pickSfxDir();
    QDir().mkpath(m_dir);

    auto write = [this](const QString &name, const QVector<float> &samples) -> QString {
        const QString p = QDir(m_dir).filePath(name);
        writeWav(p, samples);
        return p;
    };

    int loaded = 0;
    // 连击升调：每 +1 档 = 升一个半音（2^(1/12)），最高 +3 半音；只作用于 TAP 鼓边
    const double semitone = std::pow(2.0, 1.0 / 12.0);
    for (int lane = 0; lane < 4; ++lane) {
        const QString tag = QStringLiteral("lane") + QString::number(lane);
        const double sc = kLaneScale[lane];
        for (int step = 0; step < kPitchSteps; ++step) {
            const QString nm = step == 0 ? QStringLiteral("tap_p_%1.wav").arg(tag)
                                         : QStringLiteral("tap_p_%1_s%2.wav").arg(tag).arg(step);
            m_tapStep[lane][step] = makePool(write(nm, synthTap(sc * std::pow(semitone, step), false)), 3);
            for (QSoundEffect *e : m_tapStep[lane][step].fx) if (e) ++loaded;
        }
        m_tapGood[lane] = makePool(write(QStringLiteral("tap_g_%1.wav").arg(tag), synthTap(sc, true)), 2);
        m_drag[lane] = makePool(write(QStringLiteral("drag_%1.wav").arg(tag), synthDrag(sc)), 3);
        m_flick[lane] = makePool(write(QStringLiteral("flick_%1.wav").arg(tag), synthFlick(sc)), 3);
        m_holdStart[lane] = makePool(write(QStringLiteral("hstart_%1.wav").arg(tag), synthHoldStart(sc)), 2);
        m_holdTick[lane] = makePool(write(QStringLiteral("htick_%1.wav").arg(tag), synthHoldTick(sc)), 2);
        m_holdEnd[lane] = makePool(write(QStringLiteral("hend_%1.wav").arg(tag), synthHoldEnd(sc)), 2);
        for (QSoundEffect *e : m_tapGood[lane].fx) if (e) ++loaded;
        for (QSoundEffect *e : m_drag[lane].fx) if (e) ++loaded;
        for (QSoundEffect *e : m_flick[lane].fx) if (e) ++loaded;
        for (QSoundEffect *e : m_holdStart[lane].fx) if (e) ++loaded;
        for (QSoundEffect *e : m_holdTick[lane].fx) if (e) ++loaded;
        for (QSoundEffect *e : m_holdEnd[lane].fx) if (e) ++loaded;
    }
    m_miss = makePool(write(QStringLiteral("miss.wav"), synthMiss()), 2);
    for (QSoundEffect *e : m_miss.fx) if (e) ++loaded;
    const bool filesOk = QFile::exists(QDir(m_dir).filePath(QStringLiteral("tap_p_lane0.wav")));
    m_ok = loaded > 0 && filesOk;
    setVolume(m_vol);
    qWarning().noquote() << "[sfx] dir =" << m_dir << "kit = drum4 (tap=rim+comboPitch drag=brush flick=snare hold=taiko)"
                         << "files =" << filesOk << "loaded =" << loaded << "ok =" << m_ok;
}

HitSfx::~HitSfx()
{
    stopAll();
}

QSoundEffect *HitSfx::makeEffect(const QString &path)
{
    auto *e = new QSoundEffect(this);
    e->setSource(QUrl::fromLocalFile(path));
    e->setLoopCount(1);
    e->setVolume(m_vol);
    return e;
}

HitSfx::Pool HitSfx::makePool(const QString &path, int count)
{
    Pool p;
    p.fx.reserve(count);
    for (int i = 0; i < count; ++i) p.fx.append(makeEffect(path));
    return p;
}

void HitSfx::fire(Pool &pool)
{
    if (!m_enabled || pool.fx.isEmpty()) return;
    pool.next = (pool.next + 1) % pool.fx.size();
    QSoundEffect *e = pool.fx[pool.next];
    if (!e || e->status() == QSoundEffect::Error) return;
    e->play();
}

void HitSfx::setVolume(double v01)
{
    m_vol = std::clamp(v01, 0.0, 1.0);
    auto apply = [this](Pool &p) {
        for (QSoundEffect *e : p.fx) if (e) e->setVolume(m_vol);
    };
    for (int l = 0; l < 4; ++l) {
        for (int s = 0; s < kPitchSteps; ++s) apply(m_tapStep[l][s]);
        apply(m_tapGood[l]); apply(m_drag[l]); apply(m_flick[l]);
        apply(m_holdStart[l]); apply(m_holdTick[l]); apply(m_holdEnd[l]);
    }
    apply(m_miss);
}

void HitSfx::playTap(int lane, int judg, int pitchStep)
{
    lane = std::clamp(lane, 0, 3);
    if (judg == 1) fire(m_tapStep[lane][std::clamp(pitchStep, 0, kPitchSteps - 1)]);
    else if (judg == 2) fire(m_tapGood[lane]);
}

void HitSfx::playDrag(int lane) { fire(m_drag[std::clamp(lane, 0, 3)]); }
void HitSfx::playFlick(int lane) { fire(m_flick[std::clamp(lane, 0, 3)]); }
void HitSfx::playHoldStart(int lane) { fire(m_holdStart[std::clamp(lane, 0, 3)]); }
void HitSfx::playHoldTick(int lane) { fire(m_holdTick[std::clamp(lane, 0, 3)]); }
void HitSfx::playHoldEnd(int lane) { fire(m_holdEnd[std::clamp(lane, 0, 3)]); }
void HitSfx::playMiss() { fire(m_miss); }

void HitSfx::stopAll()
{
    auto stop = [](Pool &p) { for (QSoundEffect *e : p.fx) if (e) e->stop(); };
    for (int l = 0; l < 4; ++l) {
        for (int s = 0; s < kPitchSteps; ++s) stop(m_tapStep[l][s]);
        stop(m_tapGood[l]); stop(m_drag[l]); stop(m_flick[l]);
        stop(m_holdStart[l]); stop(m_holdTick[l]); stop(m_holdEnd[l]);
    }
    stop(m_miss);
}