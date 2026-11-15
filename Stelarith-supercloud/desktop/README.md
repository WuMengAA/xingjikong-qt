# 星集控 · 超级云端桌面控制台

> 这是**用项目里已有的 QML 移植层搭的桌面控制台**，不是另起一套前端框架。
> 依据：`Stelarith-viewer-qt/qml/pages/home/arc/README.md` —— 那个 `arc/` 目录是
> TKCode.Arc 1.1.0（Avalonia/C#，MIT）按真源码重写的 Qt/QML 层，
> **整目录拷出去即可运行**，零宿主依赖、零 QtQuick.Controls、零二进制资产。
> 本工程直接把 `arc/` 原样拷进 `qml/arc/`，140 个文件一行没改。

## 0. 它是什么

一个独立的 Qt 6 / QML 窗口，跟 Python 那套 `supercloud/*.py` **同一个真源**：

- 界面显示的数据全部来自 `python supercloud.py snapshot` 的一次 JSON 输出；
- 按钮点下去全部翻译成 `python supercloud.py act <op>` / `setup-apply` /
  `enroll-issue` / `enroll-revoke` 一次 CLI 调用；
- 所以网页控制台、CLI、桌面控制台三者的结论不会互相打架 ——
  它们读的是同一份 `snapshot.py`。

**这里没有业务逻辑**。C++ 只做三件事：找 Python、跑一条命令、把 JSON 拆成具名属性。
把判断搬进 C++ 会立刻产生第二套真源。

## 1. 目录

```
desktop/
├── CMakeLists.txt              # 独立 CMake 工程（只链 Qt6 Core/Gui/Qml/Quick）
├── README.md
├── src/
│   ├── main.cpp                # 装配：引擎 + Backend + Main.qml + 自检钩子
│   └── ConsoleBackend.{h,cpp}  # 唯一桥梁：QProcess 跑 CLI，JSON → Q_PROPERTY
├── qml/
│   ├── Main.qml                # 外壳：Window + 侧栏 + 顶栏 + 内容区
│   ├── Shell.qml               # 状态条 + 错误条 + 页面 Loader
│   ├── pages/                  # 5 个页面（总览/初始化/接入设备/体检/日志）
│   └── arc/                    # 140 文件整目录拷贝，不改动
└── build/                      # 本地构建产物（.gitignore 忽略）
```

## 2. 为什么不用 QtQuick.Controls / 不并进 viewer-qt

| 取舍 | 理由 |
|---|---|
| 不用 `QtQuick.Controls` | `arc/` 是纯 `QtQuick 2.15` 实现；引入 Controls 会在目标机缺 Basic 风格插件时打一堆警告，而这个程序一个原生控件都不用 |
| 独立 CMake 工程 | 生命周期不同（随一体化包发货 vs viewer 自有发版节奏）；依赖极轻（4 个 Qt 模块，没有 FFmpeg/VNC/网络层）；可单独拷走 |
| `adapter-static` 之类不适用 | 这是 Qt 不是 Web，QML 全部编进 qrc，目标机没有"缺一个 .qml 文件"这种故障 |

## 3. 构建（Windows / Qt 6.12 / MSVC2022 x64）

```bat
call "C:\Program Files (x86)\Microsoft Visual Studio\18\BuildTools\VC\Auxiliary\Build\vcvars64.bat"
set PATH=D:\QTqwq\Tools\Ninja;D:\QTqwq\Tools\CMake_64\bin;D:\QTqwq\6.12.0\msvc2022_64\bin;%PATH%
cmake -S . -B build -G Ninja -DCMAKE_BUILD_TYPE=Release -DCMAKE_PREFIX_PATH=D:/QTqwq/6.12.0/msvc2022_64
cmake --build build -j 4
```

产物 `build/stelarith-console.exe`。**开发机从源码树直接跑**：
`findRoot()` 从 exe 往上找 `supercloud.py`，找不到会显式报错，不会静默空白。

## 4. 打进一体化包

```bash
python tools/build.py --blank --with-desktop --zip --name stelarith-supercloud-blank
```

`--with-desktop` 会：

1. 检查 `desktop/build/stelarith-console.exe` 存在（**没有就整包失败**，不静默发个没控制台的包）；
2. 拷 exe + Qt 运行时（核心 dll / QML 模块目录 / `platforms` / `imageformats`）；
3. 依赖清单来自 `windeployqt --list relative` 的实测输出，不是猜的。

★ 三个只有真装过才会知道的坑，已经写进 `tools/build.py` 与 `src/main.cpp`：

- **只带 `Qt6Quick.dll` 不够**：`import QtQuick 2.15` 是独立的 QML 模块
  （`qml/QtQuick/qmldir` + `qtquick2plugin.dll`），少了会报
  `module "QtQuick" is not installed`，窗口直接起不来。
- **`arc/` 的图标是 `data:image/svg+xml;utf8,...`**：不带
  `imageformats/qsvg.dll` 会刷一屏 `Unsupported image format`、图标全空。
  所以 `main.cpp` 里显式 `addLibraryPath(exeDir)`。
- **离屏自检要 `qoffscreen.dll`，真 GUI 要 `qwindows.dll`**，两个都带。

## 5. 验证（实跑证据）

| 检查 | 结果 |
|---|---|
| `cmake --build` | `BUILD_EXIT=0`（7 个 ninja 步全绿） |
| `qmllint` 十一个页面 | 0 error（只有 `Backend` 是上下文属性的 unqualified 告警，属预期） |
| 离屏自检 `STE_CONSOLE_SELFTEST_MS=1500` | `SELFTEST rootObjects= 1` + `SELFTEST_QUIT`，exit 0，零 QML 警告 |
| `tools/verify.py --dir dist/...` | **VERIFY PASS 79 / FAIL 0**（其中 11 条是桌面控制台：exe/Qt运行时/双平台插件/SVG插件/自检退出0/rootObjects=1/图标能解码/9页全实例化/9页零警告/ArcAdminApp 接法） |
| 逐页自检 | `STE_CONSOLE_SELFTEST_MS=3200` 自动切 9 个 section（overview/setup/enroll/doctor/logs/network/tokens/backup），9 页零运行时警告 |
| CLI 契约 | `config-apply` 从 stdin 读补丁真改端口/站点名且保留其它段；`tokens-regen` 四把全变；`snapshot` 带 tls/relay/backup/backups |
| 真 GUI 截图 | `QT_QUICK_BACKEND=software` 下 `PrintWindow` 实拍 1296×740：侧栏五项、总览三卡、服务控制四按钮、健康探测、网络读数全部上屏 |

★ 白屏教训：Qt Quick 默认走 GPU swapchain，`PrintWindow` 抓到的窗口是纯白
（**不是渲染失败**）。改用 `QT_QUICK_BACKEND=software` 后画面完整。
截不到图时别急着改 UI，先排除抓图手段本身。

## 5.1 核心补齐（异步 + 配置闭环）

**异步**：第一版 `ConsoleBackend` 用 `waitForFinished` 同步等子进程，云端重启那十几秒窗口是「未响应」白板，违反 §10.9。现改为 `QProcess` 信号驱动 + `QQueue<Command>` 单飞 + `QTimer` 超时，UI 全程可交互；写操作完成后自动排一次 `refresh()`，读数立刻跟上。

**配置闭环**：桌面端原来只有只读 + 4 个动作，Python 后端的配置能力没有入口。现补齐：

| 页面 | 能力 | 真源 |
|---|---|---|
| 网络与域名 | bindHost / bindPort / publicBase / 反代 / TLS / 中继 | `applyConfig(patch)` → `config-apply --stdin` → `api._merge_sections()` |
| 令牌 | 四把打码显示 + 手打「重新生成」四字才允许重生成 | `regenTokens()` → `tokens-regen` |
| 备份 | 策略（间隔/保留/加密/异地目录）+ 立即备份 + 已有清单 | `applyConfig` / `act("backup")` / `snapshot.backups` |

补丁从 **stdin** 传而不拼命令行：配置里有反斜杠路径、引号、中文，任何一层 shell 转义都会吃掉它们（这条在本项目踩过两次）。

**逐页自检**：`STE_CONSOLE_SELFTEST_MS` 会每 250ms 切一个 `section`，把 9 个页面全部实例化。只在首页验「rootObjects=1」会漏掉「某一页写错属性」——本批真靠它抓到两个缺陷：`RelayCard` 以 `ArcCard` 为根导致 `th=null`（13 条 TypeError）、`tone:"neutral"` 触发 arc 层缺失的 `Badge.NeutralBackground` 令牌告警。

## 5.2 按 arc/README.md §0.2 接入完整后台（m33240 之后）

用户三次指向 `Stelarith-viewer-qt/qml/pages/home/arc/README.md`，前两版只借了
`Card/Button/Sidebar` 零件自己拼外壳，**没用 README §0.2 里那个完整后台应用**。
这一版按逐字接法补上：

```qml
import "arc" as Arc
Arc.ArcAdminApp { anchors.fill: parent; section: "dashboard" }
```

- 新增 [ArcConsoleView.qml](<qml/pages/ArcConsoleView.qml>)：整个 `ArcAdminApp`
  原样跑起来（17 栏侧栏 + Dashboard/Customers/Team/Billing/Settings），
  切到这一页时 `Main.qml` 隐藏自绘 Sidebar/TopBar/Shell，让 arc 独占窗口，
  **不搞两套外壳并存**。
- 新增 [ArcData.js](<qml/pages/ArcData.js>)：把它的四个数据源从
  `SampleData.js` 的假商业数据换成本实例的**真读数**（`Backend` 快照）。
  领域重映射：Customers→接入凭证、Dashboard KPI→初始化/凭证/设备/备份、
  Workspace→站点身份+四把令牌、Billing→备份策略与清单。
  `days/revenue/previous` 刻意留空：**没有时序采集就不画趋势线**，不编曲线。
- 主题能力全用上：`ArcThemeSwitcher` 切深浅、`ArcSegmented` 切 8 个强调色，
  都是 README §4 里 `ArcAdminApp` 的公开接口 `setDark()/setAccent()`。
- 工具条用 `返回控制台` 回到业务页；`arc/` 140 个文件仍**一行未改**，
  上游的英文文案（"Revenue" / "How the business did..."）如实保留，不擅自翻译。

★ 逐页自检抓到两个只有真跑才暴露的坑：
① `property var data` 覆盖 `Item` 基类的 `default property data`（子项列表），
   导致子项 `parent` 解析成 null（`Cannot read property 'width' of null`）→ 改名 `arcData`；
② 工具条在 `ArcAdminApp` 声明**之前**引用 `app.themeObj`，绑定初次求值时 app 未构造完
   → 工具条自带一个 `ArcTheme`，只把 `dark/accentIndex` 绑到公开属性同步。

`tools/build.py --with-desktop` 现在会额外把 `qml/*.qml` 与 `qml/pages/*` 的源码
拷到 `desktop/src-qml/`（qrc 已编进 exe，这份只给人排障/对照），
`verify.py` 断言 `ArcConsoleView.qml` 里真的写了 `Arc.ArcAdminApp`
而不是又只借零件。

## 6. 未验证（如实）

- 干净的 Windows（无 Qt 无 MSVC 运行库）没真装一份；只在构建机上验过。
- 桌面控制台的「启动云端 / 重启 / 停止 / 备份」按钮走的是 CLI 通路，
  离屏自检只验了 QML 加载与按钮存在，**没有在真 GUI 里逐个点一遍**。
- 「签发凭证」返回明文码在界面显示一次；作废只按表格行 id 调 CLI，未验并发。
- 装机包（bat / agent.env）仍由网页控制台生成，桌面端刻意不重复实现下载。
- `findRoot()` 的六层路径在「Program Files 安装 + 快捷方式 cwd 不同」组合下
  只验了源码树与包根两种。

## 7. 许可

`qml/arc/` 是 MIT 移植层，`LICENSE` 与 `THIRD-PARTY-NOTICES.md` 随目录原样保留；
上游 Arc Pro 组件/文案未使用。本工程其余 C++/QML/文档归星集控项目。
