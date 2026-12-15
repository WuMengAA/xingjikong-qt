# 星集控 · xingjikong-qt

面向学校的一体化教室集控开源平台（全栈 MIT）。教室一体机上的被控端默默执行（锁屏 / 关机 / 截图 / 通知 / 远控 / 课表），老师机上的管理端看得见、点得到，手机端只做精简应急，网页只做 API 出口与 OTA 兜底。

> 项目宣传页：<https://www.245959623.xyz/xingjikong/>（Vue 3 + Vite 构建，含实时灵动岛与课表渲染演示）
> 项目站点：<https://www.245959623.xyz/projects/xingjikong>

## 三端分工

| 形态 | 跑在哪 | 干什么 |
|---|---|---|
| **被控端** `StelarithAgent` | 教室一体机（Windows 托盘） | 执行云端指令、推帧、上报状态、常驻灵动岛 |
| **管理端 Qt** `viewer` | 老师机 | 实时画面墙、多路并发监控 |
| **管理端 Web** `/admin` `/org` | 任意浏览器 | 设备/在线数、校区班级归属、指令、事件、OTA |

同一功能只落在其中一处，不做第二套实现。

## 核心能力

- **灵动岛** — 贴顶常驻：时钟、日期、下一节倒计时、今日课表方块，四类读数不挡教学软件；铃铛收通知、工具面调音量与通知黑名单；可卷帘收纳成一支箭头。
- **课表体系** — 档案 → 课表群 → 每天一张日课表 → 时间表。**每张日课表可单独绑时间表**：周五提前放学、周日只上晚自习，各自一张作息。时间表甘特式编辑：0:00–23:59 固定轴、拖上下边框改单节起止、拖块体整块平移、5 分钟吸附、课间可增删改名。
- **设备管控** — 批量锁屏 / 关机 / 截图 / 通知 / 音量 / 护眼，按班级或全校下发，回执逐台可见。
- **通知广播** — 弹幕 / 全屏三档、快捷回复、过期消息拦截。
- **静默升级** — NSIS 安装包 + 云端静默非覆盖安装，版本目录并存可回退。
- **远程协助** — H.264 帧经 WS 中继，键鼠坐标回传。
- **插件市场** — TTS 等能力做成可选扩展，与主程序升级解耦。

## 版本

当前开发版 `0.7.6-dev`，`0.7.7-release` 筹备中。版本号唯一出处是仓库根 `VERSION`，其余六处副本由 `scripts/version.mjs` 生成，改号走 `version-guard` 闸门。

## 目录

```
Stelarith-control-qt/   被控端（Qt / QML，教室一体机）
Stelarith-viewer-qt/    管理端（Qt / QML，老师机）
Stelarith-cloud/        云端中转与 API
Stelarith-shared-qml/   两端共用 QML（主题令牌、QtShadcn、灵动岛组件）
ai-docs/                设计、规范与发版记录
scripts/                构建、版本、发布工具
```

## 开发

```bash
node scripts/version-guard.mjs status      # 改版本号前先看锁
node scripts/version.mjs bump --stage dev  # 开新一轮 dev 号
cmake --build Stelarith-control-qt/build --target stelarith-agent-qt
```

构建前置：Qt 6.12（msvc2022_64）、MSVC Build Tools、Ninja。详细流程见 `AGENTS.md`。

## 图标

蓝星芒 X：移动端标的矢量重绘版。被控端 `app.ico` 右下角带青绿状态点用于区分，管理端保持纯标。

## License

[MIT](./LICENSE)
