# 星集控 · 引导看门狗（Stelarith Guard）

> 2026-12-02 立项。**v0.1 骨架已可编译**，未发版、未部署。

## 一句话

主程序的 OTA 和主程序是同一份代码 —— 机器卡在哪个版本，它的升级逻辑就是哪个版本。
这个 exe 只做「查清单 → 下载 → 校验 → 替换 → 拉起」，把老机器从死循环里捞出来。

## 为什么必须独立

| 场景 | 主程序 OTA | Guard |
|---|---|---|
| 设备在线、正常版本 | ✅ 自动升 | 不插手 |
| 设备离线很久、上线后 | ✅ 收到 register 回执即知道有新版 | 不插手 |
| **主程序崩溃 / 起不来** | ❌ 它自己就是坏的 | ✅ 换掉 exe |
| **卡在极老版本、OTA 模块有 bug** | ❌ 旧代码升不动自己 | ✅ 不依赖主程序任何代码 |
| **磁盘只剩几百 MB**（主程序要求 ≥400MB） | ❌ 直接放弃 | ✅ 先清理 pkg 再升 |
| 上课时段 | ❌ 门会拦（设计如此） | ✅ Guard 不受上课门约束，但要按部署时机用 |

## 边界（重要）

- Guard **不替代**主程序 OTA。主程序那套有上课门、空闲窗口、考试避让、回滚、托盘提示，
  是"体验层"；Guard 是"最后一道"，用错时机 = 上课重启机器，所以**默认只跑 `--once`**。
- Guard **不连业务 WebSocket**，只调 `/api/ota/latest`（管理面 Bearer）。
- Guard **不改注册表、不装服务、不写计划任务** —— 这些由安装脚本做（v0.2 补）。

## 配置 `guard.ini`（放在 guard.exe 同目录）

```ini
[guard]
base=https://control.245959623.xyz
product=agent
channel=stable
token=<CLOUD_VIEWER_TOKEN 或管理票据>
target=C:\Program Files\Stelarith\stelarith-agent-qt.exe
processName=stelarith-agent-qt.exe
intervalSec=600
```

缺 token 时清单接口返回 401，Guard 只记日志、不动文件。

## 用法

```bat
stelarith-guard.exe --once     :: 跑一轮（巡检/手动救火），返回 0=已最新或已升级
stelarith-guard.exe            :: 常驻，按 intervalSec 轮询、失败 2^n 退避（≤1h）
```

日志：`guard.log`（同目录，超过 1MB 轮转 `.1`）；下载包落 `pkg/`，覆盖前留 `*.guard-bak`。

## 构建

```bat
cmake -S . -B build -G "Visual Studio 17 2022" -A x64
cmake --build build --config Release
:: 产物 dist\stelarith-guard.exe，约 100KB，无第三方依赖
```

## 分期

- **v0.1（本次）**：单实例、配置、清单查询、下载、SHA256、替换拉起、退避。
- **v0.2**：常驻看护 —— 监控主程序"最后注册时间"，超过 N 小时没上报才出手；
  失败自动回填 `*.guard-bak`；安装脚本 + 计划任务（开机启动、每小时 `--once`）。
- **v0.3**：Guard 自身也走同一份清单升级（自替换，先写 `.new` 再由下一轮换名）。
- **v0.4**：与管理端联动 —— 管理台看到"这台机器 Guard 兜底升级过"，形成可追溯记录。

## 验收标准（v0.2 上线前必须全过）

1. 目标机 0.6.80，`--once` 后变成清单版本，日志有 sha256 一致记录；
2. 故意改坏 sha256 → Guard 拒绝执行、删除 pkg、主程序不受影响；
3. 主程序运行中执行 → 停进程、覆盖、拉起，10 秒内重新注册云端；
4. 断网执行 → 只记日志，不重试轰炸（一次失败即退出，退出码非 0）；
5. 与主程序自身 OTA 同时触发 → `g_otaBusy` 语义不冲突（Guard 覆盖前先停进程，天然互斥）。
