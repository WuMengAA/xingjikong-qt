#pragma once

#include "ChartData.h"
#include "SongCatalog.h"

#include <QElapsedTimer>
#include <QVector>
#include <QWidget>

class QAudioOutput;
class QLabel;
class QMediaPlayer;
class QTimer;
class ElaPushButton;
class ElaComboBox;
class ElaText;
class EditorPreview;
class EditorTimeline;

// 写谱器（PhiEdit 风格）：上半是四轨预览（当前时刻前后 1.6 s 的高路），
// 下半是四轨时间轴（小节/拍/吸附网格、落键、拖动改时间/轨道、右缘拖长条、右键删除）。
// 编辑对象是「某首歌的某一档谱」：standard → notesStandard，hard → notes。
// 保存：自定义曲写回 songs/<id>/chart.json（首次覆盖前备份 chart.bak.json）；
//       内置曲另存为曲库副本 edge_of_ground_edit（不动插件 assets 里的原谱）。
class ChartEditorPage : public QWidget
{
    Q_OBJECT
public:
    explicit ChartEditorPage(QWidget *parent = nullptr);

    void setSongs(const QVector<SongEntry> &songs, const QString &selectId);
    void setSong(const SongEntry &song, const ChartData &chart, const QString &diff);
    QString songId() const { return m_song.id; }
    QString diff() const { return m_diff; }
    bool dirty() const { return m_dirty; }
    int noteCount() const { return m_notes.size(); }
    void saveNow() { saveChart(); }
    void toast(const QString &text, bool warn = false);

signals:
    void songPicked(const QString &songId, const QString &diff);
    void saved(const QString &songId);
    void playRequested(const QString &songId, const QString &diff);
    void backRequested();

protected:
    void keyPressEvent(QKeyEvent *e) override;

private:
    friend class EditorPreview;
    friend class EditorTimeline;

    // ── 数据 ──
    SongEntry m_song;
    ChartData m_chart;
    QString m_diff = QStringLiteral("standard");
    QVector<ChartNote> m_notes;
    int m_selected = -1;
    QString m_toolType = QStringLiteral("tap");
    int m_snapDiv = 16;
    bool m_dirty = false;
    bool m_loading = false;
    bool m_hasAudio = false;

    // ── 时间 / 视图 ──
    double m_time = 0.0;
    double m_viewStart = 0.0;
    double m_pxPerSec = 220.0;
    bool m_playing = false;
    QElapsedTimer m_wallClock;
    double m_wallStart = 0.0;

    // ── 撤销 / 剪贴板 ──
    QVector<QVector<ChartNote>> m_undo;
    QVector<QVector<ChartNote>> m_redo;
    ChartNote m_clip;
    bool m_hasClip = false;

    // ── 控件 ──
    EditorPreview *m_preview = nullptr;
    EditorTimeline *m_timeline = nullptr;
    ElaPushButton *m_playBtn = nullptr;
    ElaPushButton *m_saveBtn = nullptr;
    ElaPushButton *m_undoBtn = nullptr;
    ElaPushButton *m_redoBtn = nullptr;
    ElaPushButton *m_delBtn = nullptr;
    ElaPushButton *m_testBtn = nullptr;
    QVector<ElaPushButton *> m_toolBtns;
    ElaComboBox *m_songCombo = nullptr;
    ElaComboBox *m_diffCombo = nullptr;
    ElaComboBox *m_snapCombo = nullptr;
    ElaText *m_status = nullptr;
    QLabel *m_info = nullptr;
    QLabel *m_selInfo = nullptr;
    QMediaPlayer *m_media = nullptr;
    QAudioOutput *m_audio = nullptr;
    QTimer *m_tick = nullptr;

    // ── 供两个画布调用 ──
    double beatSec() const { return 60.0 / qMax(1.0, m_chart.bpm); }
    double stepSec() const { return beatSec() / double(m_snapDiv); }
    double snapTime(double t) const;
    void pushUndo();
    void undo();
    void redo();
    void setTime(double t);
    void togglePlay();
    void stopPlayback();
    void onTick();
    void deleteSelected();
    void refreshInfo();
    void updateToolButtons();
    void saveChart();
    void updateViewForPlayhead();
    QString mediaPathFor(const SongEntry &song) const;
};