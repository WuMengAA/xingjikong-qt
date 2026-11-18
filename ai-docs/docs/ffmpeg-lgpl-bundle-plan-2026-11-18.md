# 被控端 FFmpeg LGPL 打包清单与合规方案（2026-11-18）

> 状态：**方案文档，尚未执行任何生产部署**。用户 m40223 选①原生硬解 + OpenGL，m40471「需要」= 同意继续绘制层并同意 DLL 打包/LGPL 合规方案。发版 / OTA / 推送 / 切版本 / 现役服务重启仍需用户单独裁决，本文档不授权这些动作。

## 1. 本机 SDK 事实（已实测，不是推演）

- 路径：`D:/Stelarith/_ffdl/ffmpeg-master-latest-win64-lgpl-shared/`
- 版本：`N-128889-g88c46fce27-20261113`，gcc 16.2.0 crosstool-NG，target mingw32。
- 配置含 `--enable-shared --disable-static --enable-version3`，`-hwaccels` 实测 cuda/vaapi/dxva2/qsv/d3d11va/opencl/vulkan/d3d12va/amf。
- `--enable-version3` = **LGPL v3 或更新**，不是 LGPL v2.1；必须按 LGPLv3 履行。
- `--disable-libx264 --disable-libx265 --disable-libxvid` = 无 GPL 编码器；不触碰 AGENTS §project-overview 的 FFmpeg LGPL 红线。
- `LICENSE.txt` 在 SDK 根；必须随部署附带。

## 2. 已打包依赖 DLL（仅复制到本机 `build/` 输出目录，未推送）

| DLL | 字节 | 用途 |
|---|---:|---|
| avcodec-63.dll | 92,595,712 | 编解码 |
| avformat-63.dll | 22,875,136 | 封装/解封装 |
| avutil-61.dll | 3,051,520 | 工具函数 |
| swscale-10.dll | 2,519,552 | NV12→RGB 转换 |
| swresample-7.dll | 751,616 | 重采样（avformat 传递依赖） |

合计约 **121.8 MB**。这五个是 VideoDecoder/VideoSurface 链接用的最小集合；未在安装包中部署。

## 3. LGPL v3 合规动作清单（部署前必须完成）

1. **附许可证全文**：把 SDK `LICENSE.txt`（LGPL v3 全文）放到安装目录 `third_party/ffmpeg/LICENSE.txt`。
2. **附来源与构建信息**：README 写明上游仓库、commit `88c46fce27`、配置串、获取日期；提供**对应源码**（上游 tarball 或 git commit 归档）随包发布，或提供至少 3 年有效的书面源码报价（本项目选随包放源码归档链接/介质，具体介质由用户裁决）。
3. **保留版权与免责声明**：所有 DLL 的版权声明随 `LICENSE.txt` 保留，不得剥离。
4. **动态链接**：我们 exe 通过 `.lib` 导入库动态链接 DLL，符合 LGPL 第 4/5 节对「单独作品」的要求，不触发静态链接的源码开放义务。
5. **修改告知**：本机未修改 FFmpeg 源码，只使用官方预编译 shared 构建；若将来改源码重编，必须显著标注修改。
6. **反向工程条款保留**：LGPL 允许为调试修改而反向工程，安装包 EULA/README 不得禁止。
7. **第三方组件清单**：配置含 libvpx/libopus/libass/libfreetype/libxml2 等多个第三方库，它们各自许可证随 FFmpeg 的 `LICENSE.txt` 分发；安装包 `THIRD_PARTY_NOTICES` 追加 FFmpeg 条目。

## 4. 部署清单（**需用户裁决后才执行**）

- exe 旁放五个 DLL（本轮已在 `build/` 本地副本验证链接，不在 `dist/`、`C:\Program Files\Stelarith`、云端 OTA 清单）。
- 附带 `LICENSE.txt` + 上游源码归档或书面报价。
- 安装包脚本（ISCC/NSIS，归他线 WIP）只在本批 CMake 接入确认后，由用户明确点单才改。
- 出包后做无 FFmpeg DLL 的降级测试：缺 DLL 时 `VideoDecoder::open()` 返回 `errorText`，QML 显示错误，不崩溃、不影响其它功能。

## 5. 源码归档与版本关系（2026-11-18 18:5x 补）

- 用户提供的源码归档：`D:/Download/ffmpeg-9.0.2.tar.xz`，12040788 B，
  SHA256 `8c3850283eb25fa026482078a04051e0be17347b09ef81a0849bec15a96e002e`。
- 用受管 Python `lzma.open` + `tarfile` 实测可读：10525 个成员，根 `ffmpeg-9.0.2/`，
  `VERSION`、`RELEASE` 均为 `9.0.2`，`README.md` / `Changelog` 完整。
- **版本关系说明**：SDK 是 2026-11-13 的 nightly 构建 `N-128889-g88c46fce27`
  （libavcodec 63.28.100 / libavformat 63.20.101 / libavutil 61.20.100）；
  源码归档是稳定版 9.0.2。两者不是同一 commit，**不满足 LGPL「对应源码」的严格口径**。
- 合规要求二选一（部署前必须完成，本轮只登记不执行）：
  ① 用这个 9.0.2 源码在相同配置下自行编译 shared DLL，并把编译产物/配置串/源码对应上；
  ② 保留 nightly 构建，另从 FFmpeg git 取 `88c46fce27` 对应 commit 源码归档随包提供。
- 当前这份 9.0.2 tarball 可先作为「上游源码可得性」凭证，但不能直接充当 nightly DLL 的对应源码。

## 6. 已验证 / 未验

- ✅ MSVC 链接 MinGW(x86_64-w64-mingw32) FFmpeg import lib（生死点1）。
- ✅ d3d11va/dxva2 硬解首帧、transfer 落 NV12（生死点2）。
- ✅ VideoDecoder 逻辑探针 14/0 + 反向验证。
- ✅ VideoSurface 逻辑探针 12/0 + 反向验证 + 离屏抓图 640x360 有真实视频帧（sha256 17adcc42…）。
- ✅ 全量 `_build_agent.py` EXIT=0（157/157 + island-parity 47/47 + ui-parity 27/27）。
- ❌ 安装包内 DLL 布局与 LGPL 附件未部署（需用户裁决发版）。
- ❌ 干净 Windows 实装（无 MSVC/无 Qt SDK）缺件行为未验。
- ❌ 真机 GUI 播放（非离屏）未验。
- ❌ 完全免回拷 GPU 直连 D3D11 纹理到 Qt RHI（本层硬解帧先回拷系统内存 NV12，再 upload GPU；另案）。
