#pragma once

#include "SyncService.h"

#include <QWidget>

class ElaPushButton;
class ElaText;
class ElaToggleSwitch;

// 同步星集控：显示宿主通道状态、待同步队列、最近同步记录；手动立即同步 / 测试推送 / 清空历史。
class SyncPage : public QWidget
{
    Q_OBJECT
public:
    explicit SyncPage(SyncService *service, const QString &playerName, QWidget *parent = nullptr);

    void setEnabledState(bool on);
    void setPlayerName(const QString &name) { m_playerName = name; }
    void setNote(const QString &text, bool error = false);

signals:
    void syncEnabledChanged(bool on);

protected:
    void paintEvent(QPaintEvent *event) override;
    void resizeEvent(QResizeEvent *event) override;

private:
    SyncService *m_svc = nullptr;
    QString m_playerName;
    ElaToggleSwitch *m_switch = nullptr;
    ElaPushButton *m_syncBtn = nullptr;
    ElaPushButton *m_testBtn = nullptr;
    ElaPushButton *m_reloadBtn = nullptr;
    ElaPushButton *m_clearHistBtn = nullptr;
    ElaText *m_note = nullptr;
};