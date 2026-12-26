#pragma once

#include <QObject>
#include <QString>
#include <QVector>

class QSoundEffect;

// 运行时合成 WAV + QSoundEffect 池的击打音效。
// 不依赖任何外部音频资源：首次构造时在临时目录写出一组短 WAV（44.1k/16bit/mono）。
class HitSfx : public QObject
{
    Q_OBJECT
public:
    explicit HitSfx(QObject *parent = nullptr);
    ~HitSfx() override;

    void setVolume(double v01);          // 0..1，同时作用于全部音效
    void setEnabled(bool on) { m_enabled = on; }
    bool enabled() const { return m_enabled; }
    bool ok() const { return m_ok; }

    void playTap(int lane, int judg, int pitchStep = 0);   // 鼓边 rim click（轻）；pitchStep 0..3 = 连击升调半音数（1.2.6）
    void playDrag(int lane);             // 鼓刷 brush（细碎）
    void playFlick(int lane);            // 轻军鼓 snare tap
    void playHoldStart(int lane);        // 中鼓 taiko（最厚重）
    void playHoldTick(int lane);         // 鼓面轻点（长条中段）
    void playHoldEnd(int lane);          // 软底鼓 kick（长条收尾）
    void playMiss();
    void stopAll();

private:
    struct Pool {
        QVector<QSoundEffect *> fx;
        int next = 0;
    };
    QSoundEffect *makeEffect(const QString &path);
    Pool makePool(const QString &path, int count);
    void fire(Pool &pool);

    static constexpr int kPitchSteps = 4;   // 连击升调档位：0 / +1 / +2 / +3 半音
    Pool m_tapStep[4][kPitchSteps];         // [lane][pitchStep] 鼓边 PERFECT
    Pool m_tapGood[4];
    Pool m_drag[4];
    Pool m_flick[4];
    Pool m_holdStart[4];
    Pool m_holdTick[4];
    Pool m_holdEnd[4];
    Pool m_miss;
    QString m_dir;
    double m_vol = 0.8;
    bool m_enabled = true;
    bool m_ok = false;
};