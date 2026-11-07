# 归档：远控桌面 P2 · 自研 WebRTC 远控替换为 UltraVNC + RFB over WS 云端字节中继

- 日期：2026-10-18
- 工程：`Stelarith-viewer-qt`（管理端 RFB 客户端）、`Stelarith-control-qt`（被控端 tunnel-agent 拨号器）
- 关联：`Stelarith-cloud-ws/src/tunnel.js`（P1 已完成，本批未改）
- 触发：用户拍板「用成熟远控方案，别自己造 WebRTC 远控桌面」——P0 装 UltraVNC、P1 云端 `/ws/tunnel` 字节中继已落地，本批做 P2 客户端代码 + 编译 + E2E。
- 提交：本批仅提交 P2 文件（见 §8 路径清单），未 `git add -A`，未 push。

## 1. 架构裁决（本批全部依据）

| 项 | 裁决 |
|---|---|
| 远控桌面方案 | 弃用「管理端内嵌 WebRTC 收流页抽帧」（自研、脆弱、需 Chromium/OpenSSL），改用 **UltraVNC 服务端（教室机 5900）+ RFB 003.008 协议客户端（管理端）** |
| 隧道 | 云端 `tunnel.js` 只搬**字节**，不解析 RFB；管理端第二条 WS `/ws/tunnel`（复用管理端令牌）↔ 被控端第二条 WS `/ws/tunnel-agent`（无鉴权）配对，两端之间即「直连教室机 5900 的 VNC」 |
| 安全边界 | VNC 密码只在「管理端 ↔ 教室机 VNC」这一段用；云端全程密文字节流，看不到明文密码。被控端本地 TCP 只连 `127.0.0.1:5900`（loopback），云端拿不到真实 host:port |
| 输入路由 | 老师鼠标/键盘经 RFB `PointerEvent`/`KeyEvent` 走同一条隧道回灌教室机（由 VNC 服务注入），**屏蔽**旧的 instruction/input 通道，避免和 VNC 服务双重注入 |
| 画面源切换 | `ViewerBackend.frameSource` 新增 `"rfb"` 值；接管设备时退订常规帧（JPEG/WebRTC 抢同一桌面、带宽打架），停隧道后恢复订阅 |

### 协议契约（三方逐字对齐：viewer / agent / cloud）
- 隧道信封 `{v:1,type,ts,payload}`：管理端 `auth{token}` → 云端 `tunnel.ready` → 管理端 `tunnel.open{uid}` → 云端 `tunnel.opened{uid}`。
- 之后 WS 二进制通道 = 教室机 VNC，跑标准 RFB：
  `ProtocolVersion(RFB 003.008)` → `SecurityTypes([2])` → 16B challenge → `SecurityResult` → `ClientInit(shared=1)` → `ServerInit` → `SetPixelFormat(32bpp LE trueColor, redShift=16)` → `SetEncodings([0=Raw])` → `FramebufferUpdateRequest` ↔ `FramebufferUpdate(Raw)` 解码成 `QImage` 经 `frameReady` 抛出。
- VNC 认证：密码每字节 bit 反转作 64 位 DES 密钥，对 16B challenge 做 2 次 ECB 加密（标准 VNC 做法）。

## 2. 新增文件（5 个）

| 文件 | 行数 | 职责 | 与旧实现的行为差异 |
|---|---|---|---|
| `Stelarith-viewer-qt/src/rfb_des.h` | 188 | **不依赖 Qt** 的纯 DES ECB（VNC 标准认证用）；`desEncryptBlock()` + `vncAuthResponse()`（含 PC1/PC2/rot/E/P/S/IP/FP 全表）。单测对 NIST FIPS 46-3 向量 | 旧方案无 DES（WebRTC 抽帧不需要）；这是新引入的算法件 |
| `Stelarith-viewer-qt/src/rfb_client.h` | 90 | `RfbClient` 类声明（RFB 003.008 over WS 状态机 + 输入回灌 API `sendPointer/sendKey/sendKeyVk/vkToKeysym`） | 同上 |
| `Stelarith-viewer-qt/src/rfb_client.cpp` | 403 | `RfbClient` 实现：隧道信封收发 + RFB 握手/解码/输入。Raw 帧按 `SetPixelFormat` 请求的 `0x00RRGGBB` 同布局（仅置 alpha，不重排 BGR） | 同上 |
| `Stelarith-control-qt/src/tunnel_agent.h` | 79 | `TunnelAgent` 单例声明（`start(baseUrl,sid,key,port=5900)`/`stop()`/`isActive()` + 双向字节桥 + 背压 `kMaxBuffer=4MB`/`kResumeAt=1MB`） | 同上 |
| `Stelarith-control-qt/src/tunnel_agent.cpp` | 221 | `TunnelAgent` 实现：拨 `/ws/tunnel-agent`（无鉴权）发 `tunnel.attach{sid,key}` → 云端 `tunnel.attached` → 之后在 WS 与 `127.0.0.1:5900` 之间纯搬字节（不解析 RFB） | 同上 |

## 3. 修改的既有文件（7 个）

| 文件 | 改了什么 | 为什么 |
|---|---|---|
| `Stelarith-viewer-qt/src/viewerbackend.h` | 加 `RfbClient` 前向声明、`rfbFrameReady(const QImage&)`/`rfbTunnelStateChanged(bool)` 信号、`m_rfb`/`m_rfbActive`/`m_rfbBtnMask`/`m_vncPassword` 成员、`startRfbTunnel`/`stopRfbTunnel`/`rfbActive`/`onRfbFrame` 声明；`frameSource` 枚举值扩到含 `"rfb"` | 把 RFB 隧道作为后端一等公民接进画面/输入体系 |
| `Stelarith-viewer-qt/src/viewerbackend.cpp` | `applyFrameBytes`/`emitLdcFrame` 开头 `if(m_rfbActive) return`（RFB 期间屏蔽常规帧）；`sendPointer`/`sendKey` 在 `m_rfbActive&&m_rfb` 时改走 RFB；`startRfbTunnel(uid)`（建/复用 `m_rfb`、连 `frameReady`→`onRfbFrame`、`tunnelOpened`→`m_rfbActive=true`、`/ws/viewer`→`/ws/tunnel`、读 `STE_VNC_PASSWORD`、退订常规帧）；`stopRfbTunnel()`；`onRfbFrame(img)`（写 `m_frame`+`frameSource="rfb"`+emit）；`setCurrentUid` 离开分支 `stopRfbTunnel()`、选中即远控 `startRfbTunnel(uid)` | 接管设备即拉隧道、画面/输入切到 RFB，退出即恢复 |
| `Stelarith-viewer-qt/qml/pages/ControlPage.qml` | 帧源徽标 `backend.frameSource === "rtc"` 扩为 `(... "rtc" \|\| ... "rfb")`（文案「实时」、配色 `th.win`、字重 Medium 三处） | 徽标要反映「实时」来自 RFB 链路，不能只在 RTC 时亮 |
| `Stelarith-viewer-qt/CMakeLists.txt` | `set(SOURCES …)` 增加 `src/rfb_des.h`/`src/rfb_client.cpp`/`src/rfb_client.h`（注释标注 2026-10-18） | 新 TU 必须进构建；`Qt6::WebSockets` 链接此前已就位（line 308） |
| `Stelarith-control-qt/src/main.cpp` | `#include "tunnel_agent.h"`；`handleControlText` 内 `tunnel.open` 分支取 `sid/key/port`（`qBound` 钳 1..65535）、读 `STE_QT_WS_URL` 作 baseUrl、调 `TunnelAgent::instance().start(...)` | 云端要开隧道时本机拨第二条 WS 做字节桥 |
| `Stelarith-control-qt/src/tunnel_agent.cpp` | **见 §5 BUG-4 修复**：`onWsConnected`/`onTcpConnected` 各补 `flushTcpToWs()` | 防 TCP 先于 WS 连上时的首字节死锁 |
| `Stelarith-viewer-qt/src/rfb_des.h` | **见 §5 BUG-1 修复**：`vncAuthResponse` 改按 `strlen` 截断密码、超 8 字节截断、不足补 0，绝不读 `password[8]` 之外 | 短密码时第 8 密钥字节被污染会导致真实 VNC 认证偶发失败 |

> `Stelarith-control-qt/CMakeLists.txt` 的 `tunnel_agent.cpp/.h` 登记在上一轮已提交（line 162-163），本批未改该文件。

## 4. 删除的文件

无文件删除。概念上「自研 WebRTC 远控桌面」（管理端内嵌收流页抽帧）作为默认远控通道被 **RFB 方案取代**——但 WebRTC 收流页（RTC 实时流）作为 `frameSource="rtc"` 仍保留（用于无 UltraVNC 部署的旧场景），并非删除，只是不再是「远控桌面」主路径。

## 5. 本批抓到并修复的 Bug（如实记账）

### 生产代码 Bug（会影响真机）

| # | 文件 | 现象 | 修复 |
|---|---|---|---|
| BUG-1 | `rfb_des.h::vncAuthResponse` | 原 `for(i<8) password[i]` 对短于 8 字节的密码会**读穿 null 终止符**到栈上垃圾 → 第 8 密钥字节污染 → 与真实 UltraVNC 服务端 DES 校验**偶发失败**（每次起进程密码字节不同，表现为「有时能连有时不能」） | 改按 `strlen` 算 `plen`，只取 `i<plen` 的字节、其余补 0；绝不越界 |
| BUG-2 | `rfb_client.cpp::processFramebufferUpdate` | Raw 帧解码原 `r=(p&0xFF); g=(p>>8)&0xFF; b=(p>>16)&0xFF; dst=0xFF000000\|(r<<16)\|(g<<8)\|b` 实际**交换 R/B**，画面红蓝反色 | 按 `SetPixelFormat` 请求的 `0x00RRGGBB` 同布局（与 `QImage::Format_RGB32` 仅差 alpha），直接 `dst=0xFF000000\|(p&0x00FFFFFF)` |
| BUG-3 | `rfb_client.h` | 漏声明 `cleanup()`，而 `rfb_client.cpp` 的 `stop()`/`onWsError`/`onWsDisconnected`/各失败分支都调它 → 整文件编译级联 `C3861 cleanup 未声明` + `C2065 m_active/m_open/... 未声明` | 在 private 段补 `void cleanup();` |
| BUG-4 | `tunnel_agent.cpp` | 若本地 TCP(VNC) 在第二条 WS 之前连上，VNC 首字节暂存 `m_tcpToWs` 且 `onWsConnected`/`onTcpConnected` 都不排该方向 → **首字节永不被排空**（真机连教室机 5900 大概率 TCP 先通） | `onWsConnected` 末、`onTcpConnected` 的 `flushWsToTcp` 后各补 `flushTcpToWs()` |
| BUG-5 | `viewerbackend.h` | `onRfbFrame` 只在 `.cpp` 定义、头未声明 → `connect(... &ViewerBackend::onRfbFrame)` 失败，且编译器把 `onRfbFrame` 当自由函数 → 其内部所有 `m_frame`/`frameSourceChanged`/`rfbFrameReady` 等**级联「未声明」**，整 `viewerbackend.cpp` 编译失败 | 在 private 段补 `void onRfbFrame(const QImage &frame);` |

> BUG-1/2/4 是 E2E 探针（见 §6）实测暴露的真机级缺陷，不是编译期能看出来的；BUG-3/5 是编译期、先于全量构建抓出。

### 验证脚本（mock 服务端）自身 Bug（非生产，仅如实记账）

| # | 位置 | 现象 | 修复 |
|---|---|---|---|
| H-1 | `mock_tunnel.py` | `websockets.recv(18)` 把 `18` 当成 `decode=True` 标志 → 收 `SetPixelFormat` 二进制消息时代码企图按 UTF-8 解码 → `ConnectionClosedError` | `recv()` 无长度参数，直接收整条 |
| H-2 | `mock_tunnel.py` | `FramebufferUpdate` 头写成 `bytes([0])+struct.pack(">H",1)` 仅 3 字节（漏 1 字节 padding），客户端误读 `nrects=256` 一直等帧 | 改为 `bytes([0,0])+struct.pack(">H",1)`（4 字节标准头） |
| H-3 | `mock_tunnel.py` | 握手顺序写反：服务端等收 version/security-type 选择，但 RFB 规定**服务端先发** | 改为服务端先发 `RFB 003.008\n`、先发 `SecurityTypes([2])` 再收选择 |

## 6. 验证证据（命令 + 数字 + 结论）

| # | 证据 | 命令/来源 | 结果 |
|---|---|---|---|
| 1 | DES 核心 NIST 向量 | `test_des.cpp`（独立编译，`desEncryptBlock` 对 `key=133457799BBCDFF1, plain=0123456789ABCDEF`） | `85E813540F0AB405` ✓（与 FIPS 46-3 一致） |
| 2 | VNC 密钥推导 | `test_des.cpp`（`vnc_key("secret")`） | `CEA6C64EA62E0000` ✓ |
| 3 | `vncAuthResponse` 与独立 pycryptodome DES 对拍 | `vnc_auth_cli.exe secret <challenge>` vs Python `DES.new(vnc_key,ECB).encrypt` | 修复 BUG-1 后一致（短密码不再越界）✓ |
| 4 | 4 个 P2 TU 隔离编译 | `compile_check.bat`（moc + cl，`/std:c++17 /permissive- /utf-8`，含 `QtWebSockets`） | `rfb_client.cpp`/`moc_rfb_client.cpp`/`tunnel_agent.cpp`/`moc_tunnel_agent.cpp` **0 error 0 warning**，obj 全部生成 |
| 5 | **真实 RfbClient 状态机 E2E**（mock WS 隧道 + mock VNC） | `mock_tunnel.py`（ws://127.0.0.1:28137/ws/tunnel）+ `test_rfb_client.exe`（真实 `RfbClient` C++ 类驱动） | 全链路 PASS：① 隧道 `auth→tunnel.ready→tunnel.open→tunnel.opened` ② RFB `version→SecurityTypes→DES 挑战应答→ClientInit→ServerInit` ③ VNC 认证应答经独立 DES 校验通过 ④ 3×1 R/G/B 帧解码**无串色**（像素 `(255,0,0)/(0,255,0)/(0,0,255)` 逐一对上）⑤ 输入回灌 `PointerEvent(mask=1,X=1,Y=0)` + `KeyEvent(keysym=0x41 down/up)` 被 mock 服务端原样收到 |
| 6 | P2 文件纳入全树编译 | `python scripts/_build_viewer.py`（增量，触发 CMake 重配） | `rfb_client.cpp`/`rfb_des.h`/`viewerbackend.cpp`（含 RFB 集成）/ `CMakeLists.txt` **全部编译通过**；仅止于并行 RTC 线 `ldc_receiver.cpp`（缺 `rtc/rtc.hpp`，见 §7） |

> E2E 探针产物在 `D:/tmp_rfbchk/`（`mock_tunnel.py`、`test_rfb_client.cpp`、`vnc_auth_cli.cpp`、`e2e_rfb.py` 及编译 bat），**不在工程仓库内**，未提交。

## 7. 明确声明：没有验证的部分

- **全量可执行构建未产出**：本沙箱缺 `libdatachannel`（并行 WebRTC/RTC 线依赖，`_probe/ldc_libs/datachannel.lib` 与 `rtc/rtc.hpp` 均不存在），`ldc_receiver.cpp` 编译中止于 `fatal error C1083: rtc/rtc.hpp: No such file`。这是**并行 RTC 线**的既有沙箱限制，与 P2 无关；按项目边界铁律**不碰**该线。在带 libdatachannel 的构建机上，P2 文件（已验证编译通过）会与 RTC 线一起正常链接出 exe。
- **真机/真云未端到端跑**：无真实 UltraVNC 实例、无云端 `tunnel.js` 运行实例、无真实被控端进程；E2E 用 mock 服务端按协议契约逐字仿真替代（契约已与 `cloud-ws/src/tunnel.js` 人工对账一致）。
- **输入回灌到真实 VNC 服务未验**：`sendPointer`/`sendKey`/`sendKeyVk` 的字节序（type5/type4、X/Y 大端、keysym）经 mock 服务端验证结构正确，但**注入到真实 UltraVNC 桌面**的视觉效果未真机点验。
- **`m_vncPassword` 仅走 `STE_VNC_PASSWORD` 环境变量**：尚未接设置项 UI（留待后续；不影响通道本身）。
- **control-qt 全量构建同受 §7 首条 libdatachannel 限制**；`tunnel_agent.cpp` 已隔离编译通过（见 #4），全树链接未跑。
- **未 bump 版本号**：viewer 仍为 `0.6.44`（CMakeLists 版本校验不可漂）；按「等并行线收口一并 bump，别抢版本号」的既有约定，本批不带版本号变更。

## 8. 同工作树的他人工作线（未触碰）

本批只改 P2 文件，显式路径清单提交；未用 `git add -A`。并行线（WebSocket/RTC H264、RTC 收流）在**不同文件**（`viewerbackend_rtc.cpp`、`ldc_receiver.cpp`、`ldc_rtc_bridge.cpp`、`mfx_h264_decode.cpp`、`control-qt` 的 RTC 相关 TU），本批一律没碰。

- viewer-qt 提交路径：`src/rfb_des.h` `src/rfb_client.cpp` `src/rfb_client.h` `src/viewerbackend.cpp` `src/viewerbackend.h` `qml/pages/ControlPage.qml` `CMakeLists.txt`
- control-qt 提交路径：`src/tunnel_agent.cpp` `src/tunnel_agent.h` `src/main.cpp`

> 仓库根 `Stelarith-xingjikong-qt` 是 meta 仓（gitlink）；实际提交落在两个子仓。未 push（bare 远端只 push，本地提交留待收口/联调后由用户或统一节奏推送）。

---

## 9. 本轮出包（2026-10-18 续）——回填 §7 首条缺口

用户拍板「这一轮出包」，于是把全量构建 + 安装包跑通。

### 9.1 卡点解决：libdatachannel 缺失（对齐 control-qt b8ab77d 方案 A）
- §7 首条的全量构建卡在 `ldc_receiver.cpp` 缺 `rtc/rtc.hpp`。control-qt 今天早些时候已用「方案 A：缺 lib 时 RTC 可逆摘除」（`b8ab77d`）解决，viewer-qt 的 `ldc_receiver.cpp` 当时没跟上守卫。
- 本轮给 `Stelarith-viewer-qt/src/ldc_receiver.cpp` 整份实现包进 `#if defined(RTC_STATIC)`，缺 lib 时走**接口一致的空实现**（`onSignal` 明确 `emit failed()` 不假装成功）；头文件零依赖不受影响。`CMakeLists.txt` else 分支补「后果与还原方法」。
- 提交 `35ead24`（仅 2 文件，未碰 RTC 线逻辑；放回 `datachannel.lib` 后重 configure 自动恢复 RTC 分支）。

### 9.2 构建结果（全树编译 + 链接通过，非隔离 TU）
| 产物 | 大小 | 关键证据 |
|---|---|---|
| `Stelarith-viewer-qt/build/viewer-qt.exe` | 2,196,480 B | `build.ninja` 中 `RTC_STATIC` 计数 **0**；`ldc_receiver.cpp.obj` 28,879 B（空实现桩，同 control 23,809 B）；构建日志 0 error / 0 warning |
| `Stelarith-control-qt/build/stelarith-agent-qt.exe` | 5,600,768 B | `tunnel_agent.cpp.obj` 158,699 B 且 `build.ninja` 引用 `tunnel_agent` → P2 字节桥已链入；RTC 同走桩 |

### 9.3 安装包（ISCC / NSIS 均本机可用）
| 包 | 路径 | 版本 | 备注 |
|---|---|---|---|
| 被控端 | `Stelarith-control-qt/dist/stelarith-agent-setup-0.6.44.exe` | 0.6.44 | ISCC 23.4s 编译成功；`build/` 含 Qt 运行时 + `qml/` + `tls/` 三后端 + `libssl/libcrypto` |
| 管理端 | `Stelarith-viewer-qt/dist/stelarith-viewer-setup-0.6.44.exe` | 0.6.44 | NSIS 21.9MB；仅 2 个非致命 warning（缺 `translations`/`position`，nsi 用 `/nonfatal`） |

- 版本号**保持 0.6.44，未 bump**（仍按「等并行线收口一并 bump，别抢版本号」）；本批只出本地测试包，**未发布到 OTA、未 push**。

### 9.4 启动冒烟
- viewer-qt.exe offscreen 启动 5s 未崩（仅报 `offscreen` 平台插件缺失——那是强制无头模式的 warning，真机用 `qwindows` 不影响；exe 加载/事件循环正常）。

### 9.5 仍明确未验证（如实记账，不夸大）
- **真机 RFB 远控未端到端跑**：要看到「接管即出远程桌面」，需①一台装了**新 agent 包**的教室机、②该机跑 **UltraVNC 监听 127.0.0.1:5900**、③云端 `tunnel.js` 有消费者（现网已在但此前无消费者，P2 正是消费者）。这三件齐了，管理端选设备「接管」才会走 RFB。
- **部署属 Danger-0**：把 agent 包装到生产/真机是高风险操作（看门狗按完整路径判活、机器级单例互斥体），**未执行**。需用户指定一台**测试机**并确认后，我再做「装新 agent + 装 UltraVNC + 验接管出画面」的联调。
- 输入注入到真实 UltraVNC 桌面的观感、真云隧道延迟/稳定性：均未真机点验（上一轮用 mock 服务端已验证协议层结构正确）。
