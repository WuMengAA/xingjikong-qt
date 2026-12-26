# ENDFIELD 音游 · 大地の閾を探して（星集控被控端插件）

星集控（Stelarith-control-qt）的**插件式小游戏 / 音游**：Qt 6 Widgets + ElaWidgetTools-Plus 原生桌面应用，联动《大地の閾を探して》MV 与 174 BPM 四键谱面，支持键盘与触屏。

- 插件 id：`game`　版本：`1.2.0`　运行时：`native`　入口：`bin/EndfieldRhythm.exe`
- 内置曲：`edge_of_ground`（STANDARD Lv.7 641 键 / HARD Lv.10 1065 键，174 BPM，113.78 s，16 分音符网格）
- 玩法：四轨下落式，TAP / HOLD（长条按住到尾）/ FLICK（黄色箭头）/ DRAG（小方块拖拽任意键可接）；判定 PERFECT ±65 ms、GOOD ±135 ms；满分 1,000,000，全 PERFECT 评级 φ
- 画面：MV 同步（QMediaPlayer + QVideoSink 后台取帧，不可用时自动切程序化舞台，不影响判定）；结算页含分数 / 准确率 / 最大连击 / 判定分布 / EARLY·LATE

## 1.2.0 内容地基 + 写谱工作台

左侧导航 6 页（游玩 / 结算时导航自动隐藏）：

| 页面 | 能力 |
|---|---|
| 主界面 HOME | 当前曲目海报 + BEST 成绩 chip、谱面设置（难度 / 速度 / 延迟 / MV / 自动演示）、START；自动演示不入榜 |
| 曲库中心 LIBRARY | 曲目列表 + 详情（BPM / 时长 / 两档键数 / 各档最佳）+ IMPORT / REMOVE / REFRESH / PLAY；↑↓ 选曲、ENTER 开始、双击开始 |
| 排行榜 RANKING | 按 曲目 × 难度 分组，TOP 50；列：# / PLAYER / SCORE / ACCURACY / GRADE / MAX COMBO / DATE；CLEAR 清空当前组 |
| 设置 SETTINGS | 玩家名（≤16 字）、音量 0–100、默认难度、音符速度（0.75 / 1.0 / 1.25 / 1.5）、延迟 ±300 ms、自动演示、MV、同步星集控开关；RESET 恢复默认、OPEN DATA 打开数据目录 |
| 同步星集控 SYNC | 宿主通道状态（已连接 / 等待握手 / 未随宿主启动）、待同步条数、最近同步时间、PENDING QUEUE / RECENT SYNC 两栏、SYNC NOW / TEST PUSH / RELOAD |
| 写谱 EDITOR | PhiEdit 风格 4 轨写谱器：上方四轨实时预览（未来 1.6 s），下方时间轴钢琴卷（小节 / 拍 / 吸附网格）；双击空白落键，拖动改时间 / 轨道，长条右缘拖动改时长，右键删除，滚轮缩放，空白拖动 / 标尺点击定位；SHIFT+滚轮平移；方向键微调、Ctrl+C/V、Ctrl+Z/Y、Ctrl+S、SPACE 播放、PLAYTEST 试玩；两档难度切换、曲目下拉、吸附 1/4~1/32 拍 |

### 写谱器（CHART STUDIO）存档规则

- 编辑对象：`standard` → `chart.json` 的 `notesStandard`；`hard` → `notes`；另一档与 `sections` / `lineKeys` / `meta` 原样保留。
- 自定义曲：写回 `songs/<id>/chart.json`（首次覆盖前备份 `chart.bak.json`），并同步 `song.json` 的 bpm / duration。
- 内置曲：**不动插件 assets 原谱**，另存为曲库副本 `songs/edge_of_ground_edit/`（chart.json + song.json + poster，`mv` 指回原视频）。
- 保存后自动 rescan 曲库并重读落盘谱面；自检钩子 `--test=editor` 走同一路径核对保存前后键数一致。

- 只有**手动游玩**的结算才入榜并入同步队列；自动演示 / 自检不入榜。
- 排行榜按 分数 → 准确率 → 最大连击 → 先到者 排序；每组保留 50 条；匿名玩家名统一为 `PLAYER`。
- 所有设置即时生效并持久化（`QSettings("Stelarith","EndfieldRhythmPlugin")`）。

### 曲库与数据目录

数据目录默认 `%LOCALAPPDATA%\Stelarith\plugins\game\`，`--data-dir=<dir>` 可整体重定向（自检 / 截图隔离用）。

```
<data-dir>/
├── leaderboard.json        本地排行榜（TOP 50 / 组）
├── sync.json               待同步队列 + 最近同步记录（≤60）+ lastSyncAtMs
└── songs/<id>/             用户导入曲（内置曲不在此处，随包 assets/ data/）
    ├── chart.json          必需：bpm / duration / notes（HARD）/ notesStandard（STANDARD）/ sections；只写一份时另一档复用
    ├── song.json           可选：title / subtitle / artist / bpm / duration / poster / mv
    └── poster.* / cover.* / mv.mp4 / video.mp4 / mv_av.mp4   可选素材，自动发现
```

IMPORT 复制整个文件夹进 `songs/<id>/`（重名自动加 `_2`，失败清理半成品）；内置曲不可 REMOVE。

### 同步星集控（本地宿主通道）

- 手动游玩的成绩入队 `sync.json`；若处于星集控宿主拉起状态（`STE_PLUGIN_PORT` 存在且 hello/welcome 握手成功），立即经 PluginLink `notify` 推送灵动岛胶囊（载荷 `kind:"island"`, `from:"game"`, `severity:"inform"`）。
- 未随宿主启动 / 握手未完成时留在队列，`welcome` 到达后自动补推；`game.sync` 动作或 SYNC 页 SYNC NOW 也会触发 flush。
- 边界：这是**本机星集控宿主通道**（灵动岛通知 + 离线队列），不是远端云排行榜 / 云存档。

### 新增宿主动作

| action | 参数 | 返回 |
|---|---|---|
| `game.launch` | — | 聚焦到主界面 |
| `game.status` | — | `version` / `page` / `songId` / `trackCount` / `leaderboardRecords` / `sync{...}` |
| `game.sync` | — | 触发 flush 并返回同步状态 |
| `game.leaderboard` | `songId?` `diff?` `limit?`（1–50） | `{songId, diff, entries[]}`，默认当前曲 / 当前难度 |

## 操作

| 场景 | 键盘 | 触屏 / 鼠标 |
|---|---|---|
| 主菜单 | `Enter` / `Space` 开始，`F11` 全屏 | 控件点按 / START 按钮 |
| 游玩 | `D` `F` `J` `K` 或方向键 `←` `↓` `↑` `→` 四轨；`Esc` 暂停；`F11` 全屏 | 任意位置按屏宽分四列，支持多指同时按；长条按住到尾部；点右上角暂停 |
| 暂停 | `Esc` 继续，`R` 重开，`Q` 退出；或点按钮 | RESUME / RESTART / ABORT / FULLSCREEN 按钮 |
| 结算 | `R` 再来一次，`Esc` / `Enter` 返回主界面 | RETRY / BASE 按钮 |

## 目录结构

```
game/
├── CMakeLists.txt          独立 CMake 工程（add_subdirectory 引入 third_party/ElaWidgetTools-Plus）
├── manifest.json           星集控插件清单（.xjk 包根同名文件）
├── README.md
├── assets/                 chart.json、poster.jpg（只读素材）
├── data/                   mv_av.mp4（1280x720 h264+aac，32.9 MB）
├── src/
│   ├── main.cpp            入口与 CLI 解析
│   ├── ChartData.{h,cpp}   谱面加载（standard/hard）、pose 关键帧
│   ├── AppSettings.h       QSettings 持久化（音量 / 玩家名 / 同步开关 / 玩法项）
│   ├── GameData.h          数据目录解析（--data-dir 可重定向）
│   ├── UiStyle.h           ENDFIELD 视觉零件（配色 / 字体 / 切角 / 蓝图底 / 顶栏）
│   ├── SongCatalog.{h,cpp} 曲库扫描、导入、移出
│   ├── Leaderboard.{h,cpp} 排行榜落盘、排序、TOP 50
│   ├── SyncService.{h,cpp} 同步队列 + 宿主 notify 推送
│   ├── GameStage.{h,cpp}   时钟、判定、输入（键盘 / 鼠标 / QTouchEvent）、暂停、自检驱动
│   ├── GameStagePaint.cpp  QPainter 舞台绘制（轨道、note、HUD、特效）
│   ├── HomePage.{h,cpp}    主界面（ElaComboBox / ElaSpinBox / ElaToggleSwitch / ElaPushButton）
│   ├── LibraryPage.{h,cpp} 曲库中心
│   ├── LeaderboardPage.{h,cpp} 排行榜
│   ├── SettingsPage.{h,cpp}    设置
│   ├── SyncPage.{h,cpp}        同步星集控
│   ├── ResultPage.{h,cpp}  结算页
│   ├── PluginLink.{h,cpp}  宿主桥（仅 STE_PLUGIN_PORT 存在时连 PluginHost）
│   └── MainWindow.{h,cpp}  ElaWindow 外壳、左侧导航、页面切换、CLI 截图/自检流程
└── scripts/
    ├── build.ps1           配置 + 编译 + windeployqt
    ├── package.ps1         组装规范目录（bin/assets/data）并打 .xjk
    └── run-selftests.ps1   跑 auto / keys / touch 全曲自检并汇总
```

## 构建（Windows / Qt 6.12 MSVC / Ninja）

```powershell
pwsh -NoProfile -File scripts/build.ps1
# 等价手工命令：
# cmd /c "call vcvars64.bat && cmake -S game -B game\build -G Ninja -DCMAKE_BUILD_TYPE=Release ^
#   -DCMAKE_MAKE_PROGRAM=D:/QTqwq/Tools/Ninja/ninja.exe ^
#   -DCMAKE_PREFIX_PATH=D:/QTqwq/6.12.0/msvc2022_64"
# cmake --build game\build --target EndfieldRhythm
# windeployqt --release --no-translations game\build\EndfieldRhythm.exe
```

依赖：Qt 6.12（Core/Gui/Widgets/Multimedia/Network/Svg/WebSockets + ffmpeg 多媒体后端），ElaWidgetTools-Plus（仓内 `third_party/`，构建时 `add_subdirectory` 并链接 `Ela::WidgetTools`）。

## 运行与自检

```powershell
# 正常启动（独立运行不连宿主）
game\build\EndfieldRhythm.exe

# 截图（输出 PNG 后自动退出）
EndfieldRhythm.exe --shot=menu        --shot-path=out\menu.png
EndfieldRhythm.exe --shot=library     --shot-path=out\library.png
EndfieldRhythm.exe --shot=leaderboard --shot-path=out\leaderboard.png
EndfieldRhythm.exe --shot=settings    --shot-path=out\settings.png
EndfieldRhythm.exe --shot=sync        --shot-path=out\sync.png
EndfieldRhythm.exe --shot=game     --shot-path=out\game.png --seek=70
EndfieldRhythm.exe --shot=paused   --shot-path=out\paused.png --seek=70
EndfieldRhythm.exe --shot=result   --shot-path=out\result.png --seek=111.2

# 全曲自检（约 2 分钟/项，写 JSON 并以 0/2 退出）
EndfieldRhythm.exe --test=auto  --diff=standard --out=out\test_auto.json    # 自动演示：要求 641 PERFECT / 1,000,000 / φ
EndfieldRhythm.exe --test=keys  --diff=standard --out=out\test_keys.json    # 键盘事件注入：D F J K 走真实 QKeyEvent
EndfieldRhythm.exe --test=touch --diff=standard --out=out\test_touch.json   # 触屏事件注入：走真实 QTouchEvent
```

其他参数：`--diff=hard` 切 HARD 谱；`--auto` 强制自动演示；`--song=<id>` 指定曲目；`--data-dir=<dir>` 重定向数据目录；`--record` 让自检把这一局按手动成绩入榜 / 入同步队列（验证用，需配 `--data-dir`）。自检 `ok` 判据：`miss==0 && perfect+good==total`，auto 另加 `perfect==total && score>=999999 && rank=="φ"`。

## 打包为 .xjk 并安装到被控端

```powershell
pwsh -NoProfile -File scripts/package.ps1
# 产物：game\dist\game-1.2.0.xjk（zip/deflate，目录规范见 Stelarith-control-qt\docs\插件包规范-xjk.md）
```

包内目录：

```
manifest.json          id/name/version/entry=bin/EndfieldRhythm.exe/runtime=native/minAgentVersion=0.7.12.2/actions(4)/permissions(notify)
README.md
bin/                   EndfieldRhythm.exe + Qt6*.dll + ElaWidgetTools.dll + ffmpeg DLL + platforms/ styles/ multimedia/ ...
assets/                chart.json、poster.jpg
data/                  mv_av.mp4
```

- 校验：`Stelarith-control-qt\scripts\pack-plugin-xjk.ps1 -Src game\dist\game -OutDir game\dist`（package.ps1 已内嵌调用）；
- 安装：被控端插件目录为 `<install>\plugins\game\`（解压根），开发态可设 `STE_PLUGIN_DIR` 指向含 `game\` 的目录；解压后目录须保留 `manifest.json` 在根、`bin\` 在下一层；
- 宿主启动：control-qt 的 PluginHost 以 `<pluginDir>\<id>\bin\EndfieldRhythm.exe` 拉起原生进程，cwd=`<pluginDir>\<id>`，并注入 `STE_PLUGIN_PORT`；本程序检测到该环境变量才连接本地插件 WS；独立运行时不开任何端口；
- 运行时数据写入 `%LOCALAPPDATA%\Stelarith\plugins\game\`，设置写入 `QSettings("Stelarith","EndfieldRhythmPlugin")`（注册表），都不写安装目录。

## 已知边界与未验证项（如实记录）

- 触屏自检注入的是合成 `QTouchEvent`（真实事件路径 `event()` → `handleTouchEvent()`）；未在触摸一体机硬件上实测。
- 本机测试环境无可用音频输出设备（日志刷 `AUDCLNT_E_DEVICE_INVALIDATED`），时钟会在 800 ms 后回退内部时钟；图像帧与判定链路正常，**外放/耳机听感未验证**。
- 未在真实 Stelarith-control-qt 宿主（PluginHost / PluginsPage）里完成“启用→拉起→hello/welcome→notify 推送灵动岛”全链路联调；同步队列落盘、离线入队、`--record` 入榜已在隔离数据目录实测（见 `test-results\v11_custom_*.json`）。
- 同步星集控目前是本机宿主通道（灵动岛通知 + 离线队列），**不含远端云排行榜 / 云同步**。
- 曲库 IMPORT / REMOVE 走原生 QFileDialog / QMessageBox，GUI 对话框路径未自动化；曲库扫描、自定义曲目加载、入榜、同步入队已用隔离曲库 `demo_song` 端到端验证。
- 仅验证 STANDARD 标准谱全曲；HARD 谱已加载进 UI（1065 键）但未跑全曲自检。