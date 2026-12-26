#pragma once

#include "AppSettings.h"

#include <QWidget>

class ElaComboBox;
class ElaLineEdit;
class ElaPushButton;
class ElaSlider;
class ElaSpinBox;
class ElaToggleSwitch;

// 设置：玩家名、音量、默认难度、自动演示、音符速度、延迟校准、MV、同步星集控开关。
// 所有改动即时生效并写盘（与主界面共享同一份 GameSettings）。
class SettingsPage : public QWidget
{
    Q_OBJECT
public:
    explicit SettingsPage(const GameSettings &settings, QWidget *parent = nullptr);

    void applySettings(const GameSettings &s);
    GameSettings currentSettings() const;

signals:
    void settingsChanged(const GameSettings &settings);

protected:
    void paintEvent(QPaintEvent *event) override;
    void resizeEvent(QResizeEvent *event) override;

private:
    GameSettings m_settings;

    ElaLineEdit *m_nameEdit = nullptr;
    ElaSlider *m_volumeSlider = nullptr;
    ElaComboBox *m_diffBox = nullptr;
    ElaToggleSwitch *m_autoSwitch = nullptr;
    ElaComboBox *m_speedBox = nullptr;
    ElaSpinBox *m_offsetBox = nullptr;
    ElaSpinBox *m_laneX[4] = {nullptr, nullptr, nullptr, nullptr};
    ElaSpinBox *m_laneY[4] = {nullptr, nullptr, nullptr, nullptr};
    ElaToggleSwitch *m_mvSwitch = nullptr;
    ElaToggleSwitch *m_syncSwitch = nullptr;
    ElaPushButton *m_resetBtn = nullptr;
    ElaPushButton *m_dataBtn = nullptr;

    void emitChanged();
};