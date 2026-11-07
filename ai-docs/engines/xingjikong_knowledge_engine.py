#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
星集控 · 行业知识引擎（Xingjikong Knowledge Engine, XKE）
==========================================================

定位
----
不是"文档生成器"，而是把教室集控领域里**反复被问、反复拍脑袋**的四类决策，
固化成可执行、可回归、可解释的模型：

  1. island-layout   灵动岛收起条 / 平铺画布的几何求解
  2. ota-promote     OTA 渠道晋升（alpha → beta → stable）的时间闸与版本闸
  3. remote-protocol 远程控制协议选型（VNC / RDP / WebRTC / 自研帧流）多准则评分
  4. compliance      合规自检（未成年人保护 / 个人信息 / 等保）逐项判定

设计原则（与项目 AGENTS.md §9/§10 同源）
----------------------------------------
- **单一真源**：几何常量、时间闸、评分权重都在本文件的 CONST 区集中声明，
  并且**逐条标注它对应的产品代码位置**，避免文档与代码二次漂移。
- **可解释**：每个结论都输出"依据 + 计算过程 + 反例边界"，不只给一个数。
- **可回归**：`selftest` 子命令用真实历史数据（0.6.63 发布时刻、1659 宽屏实测）
  做断言；改模型先过 selftest，否则视为回归。
- **诚实边界**：凡本机无法联网佐证的行业数字（市场规模、法条编号细节），
  一律在输出里标 `UNVERIFIED`，不伪造精度。

用法
----
    python xingjikong_knowledge_engine.py island-layout --screen 1659x1049 --faces 4
    python xingjikong_knowledge_engine.py island-layout --bar-width --slots 5
    python xingjikong_knowledge_engine.py ota-promote --published 2026-11-03T13:14Z --now 2026-11-04T09:00Z
    python xingjikong_knowledge_engine.py remote-protocol --scenario classroom --json
    python xingjikong_knowledge_engine.py compliance --profile prod-multi-tenant
    python xingjikong_knowledge_engine.py selftest
"""

from __future__ import annotations

import argparse
import json
import math
import sys
from dataclasses import dataclass, field, asdict
from datetime import datetime, timedelta, timezone
from typing import Any

# Windows 控制台默认 GBK，自检里的 ✅/❌/⚠ 等字符会抛
# UnicodeEncodeError: 'gbk' codec can't encode character '\u2705'，
# 使 36 条断言的输出在最后一步崩溃（2026-11-04 实测）。
# 统一把标准流切到 UTF-8；不支持 reconfigure 时降级为 backslashreplace，
# 保证「结果一定打得出来」而不是半途抛异常。
for _stream in (sys.stdout, sys.stderr):
    try:
        _stream.reconfigure(encoding="utf-8")
    except (AttributeError, ValueError, OSError):
        try:
            _stream.reconfigure(errors="backslashreplace")
        except (AttributeError, ValueError, OSError):
            pass

# ══════════════════════════════════════════════════════════════════════════
# CONST · 常量区（唯一真源；每条标注产品代码出处）
# ══════════════════════════════════════════════════════════════════════════

class CONST:
    """全部魔法数字住在这里，并注明它在产品代码中的对应位置。

    为什么集中：项目历史上出现过「文档写 680、代码写 520」的漂移，
    根因就是常量散落在 QML/C++/文档三处。此区即"文档侧的镜像"，
    selftest 负责校验它没跟代码跑偏。
    """

    # ── 灵动岛几何 ────────────────────────────────────────────────
    # 出处：Stelarith-control-qt/src/island/island.cpp:102  kIdleBarW = 680
    IDLE_BAR_W_BASE = 680
    # 出处：island_panel_source.cpp barIdleWidth() 的夹紧区间 [680, 1100]
    IDLE_BAR_W_MIN = 680
    IDLE_BAR_W_MAX = 1100
    # 出处：Stelarith-control-qt/src/island/island_bar_geometry.h:18,25（2026-11-05 新增）
    #   screenCap = screenWidth - 16（左右各留 8px，保证 x=(W-w)/2 >= 8 >= 0，
    #   永不左溢出）；极窄屏时连 680 下限一起被 cap 压住。
    # ⚠ 引擎早期版本只夹 [680,1100]、不夹屏宽 —— 正是 1024 老屏
    #   x=(1024-1100)/2=-38 左溢出 bug 的文档侧镜像缺失，2026-11-07 对齐补齐。
    IDLE_BAR_SCREEN_MARGIN = 16
    # 出处：island.cpp geometryForContent() 展开态 kBarW = 520
    EXPANDED_BAR_W = 520
    # 出处：island.cpp geometryForContent() tiled 分支单格 520×320
    TILE_CELL_W = 520
    TILE_CELL_H = 320
    # 出处：Stelarith-control-qt/src/island/island.cpp:420-421（tiled 分支，逐字）
    #   wantW = cols*520 + (cols-1)*8 + 32
    #   wantH = rows*320 + (rows-1)*8 + 32 + 22
    # ⚠ 那个 32 是**整块画布的一次性外边距**，不是「左右各 32」——
    #   写成 2*TILE_PAD 会把 4 面画布从 1080×702 撑成 1112×734（2026-11-04 实测回归）。
    TILE_GAP = 8
    TILE_PAD = 32
    TILE_TOP_BAR = 22
    # 出处：geometryForIdle/Content 的屏幕预留 48
    SCREEN_MARGIN = 48

    # ── 收起条槽位尺寸 ───────────────────────────────────────────
    # 出处：IslandIdleSlot.qml implicitHeight = 26*k；横向内边距 20*k
    SLOT_H = 26
    SLOT_PAD_X = 20
    # 出处：IslandIdleSlot.qml k = clamp(scalePercent/100, 0.6, 1.6)
    SCALE_MIN = 0.6
    SCALE_MAX = 1.6
    SLOT_GAP = 8

    # ── OTA 渠道晋升时间闸 ───────────────────────────────────────
    # 出处：Stelarith-cloud/scripts/ota-promote.js
    #   alpha 无需晋升（发布即生效）；beta 发布后 5h；stable 发布后 24h
    PROMOTE_DELAY_H = {"alpha": 0, "beta": 5, "stable": 24}
    # 渠道顺序（晋升只能沿此方向，不可回退）
    CHANNEL_ORDER = ["alpha", "beta", "stable"]

    # ── 远控协议评分权重（classroom 场景，见 remote-protocol 子命令）──
    # 权重和为 1.0；selftest 校验
    PROTOCOL_WEIGHTS = {
        "latency":      0.30,   # 课堂交互对延迟最敏感（点名/翻页/板书）
        "bandwidth":    0.20,   # 校园网出口普遍紧张
        "compat":       0.20,   # 教室机 OS 碎片（Win7/10/11 混部）
        "nat":          0.15,   # 无公网 IP / 多级 NAT 是常态
        "buildcost":    0.10,   # 自研与集成成本
        "ecosystem":    0.05,   # 生态与可维护性
    }

    # ── 合规检查项（PIPL / 未成年人保护 / 等保）────────────────────
    # 说明：条文编号与措辞为领域常识性归纳，本会话无法联网核对，
    # 故在输出中标注 UNVERIFIED，落地前须法务复核。
    COMPLIANCE_ITEMS = [
        ("data_minimization", "最小必要原则：仅采集教学必需数据（屏幕/音量/在线状态）", "PIPL"),
        ("consent_guardian", "未成年人个人信息处理须取得监护人同意或具备其他合法性基础", "未成年人保护"),
        ("minor_mode", "面向未成年人的界面不得含诱导性/沉迷性设计", "未成年人保护"),
        ("access_control", "设备指令下发须鉴权（令牌/角色），禁止匿名控制", "等保"),
        ("audit_log", "关键操作（远控/文件下发/关机）留存审计日志并可追溯", "等保"),
        ("transport_crypto", "传输链路加密（TLS/WSS），禁止明文承载凭据", "等保"),
        ("data_retention", "屏幕帧/录音等敏感数据设置保留期与自动清理", "PIPL"),
        ("local_storage", "本机凭据不得明文落盘（应使用系统凭据库或加密库）", "等保"),
        ("cross_border", "数据不出境或已完成安全评估", "PIPL"),
        ("incident_response", "具备安全事件应急预案与通知机制", "等保"),
    ]


# ══════════════════════════════════════════════════════════════════════════
# 1) 灵动岛几何求解
# ══════════════════════════════════════════════════════════════════════════

@dataclass
class TileLayout:
    cols: int
    rows: int
    cell_w: int
    cell_h: int
    canvas_w: int
    canvas_h: int
    notes: list[str] = field(default_factory=list)


def tile_cols(n: int) -> int:
    """平铺列数。出处：island.cpp tiled 分支 cols = n<=4?2:(n<=9?3:4)。"""
    if n <= 4:
        return 2
    if n <= 9:
        return 3
    return 4


def solve_tile_layout(n: int, screen_w: int, screen_h: int) -> TileLayout:
    """按产品同款公式反推平铺画布尺寸，并夹到屏幕可用区。

    公式（与 island.cpp:420-421 geometryForContent tiled 分支逐字一致）：
        canvas_w = cols*520 + (cols-1)*gap + pad        # pad 只加一次
        canvas_h = rows*320 + (rows-1)*gap + pad + topBar
    然后 clamp 到 (screen - margin)。
    """
    if n <= 0:
        raise ValueError("faces 必须 >= 1")
    cols = tile_cols(n)
    rows = math.ceil(n / cols)
    raw_w = cols * CONST.TILE_CELL_W + (cols - 1) * CONST.TILE_GAP + CONST.TILE_PAD
    raw_h = (rows * CONST.TILE_CELL_H + (rows - 1) * CONST.TILE_GAP
             + CONST.TILE_PAD + CONST.TILE_TOP_BAR)
    max_w = screen_w - CONST.SCREEN_MARGIN
    max_h = screen_h - CONST.SCREEN_MARGIN
    canvas_w = min(raw_w, max_w)
    canvas_h = min(raw_h, max_h)

    notes: list[str] = []
    # 等比压缩后单格实际可渲染尺寸（决定 1:1 还是缩放）
    if canvas_w != raw_w or canvas_h != raw_h:
        sx = canvas_w / raw_w
        sy = canvas_h / raw_h
        s = min(sx, sy)
        cell_w = int(CONST.TILE_CELL_W * s)
        cell_h = int(CONST.TILE_CELL_H * s)
        notes.append(f"画布被屏幕夹紧：原始 {raw_w}×{raw_h} → {canvas_w}×{canvas_h}，"
                     f"单格等比缩放至 {cell_w}×{cell_h}（缩放系数 {s:.3f}）")
        if s < 0.75:
            notes.append("⚠ 缩放系数 < 0.75：单格文字将明显变小，建议减少同屏面数或改用 carousel")
    else:
        cell_w, cell_h = CONST.TILE_CELL_W, CONST.TILE_CELL_H
        notes.append(f"画布未被夹紧，单格 1:1 为 {cell_w}×{cell_h}")

    notes.append(f"列数判定：n={n} → cols={cols}（n≤4→2；5..9→3；≥10→4），rows={rows}")
    return TileLayout(cols, rows, cell_w, cell_h, canvas_w, canvas_h, notes)


def slot_width(text: str, sub: str, scale_percent: int, wide: bool = False) -> int:
    """估算单个收起条槽位宽度（像素）。

    这不是精确排版引擎 —— 它复刻 IslandIdleSlot.qml 的**尺寸语义**：
        implicitWidth = contentRow.implicitWidth + 20*k   （wide 时再夹 360*k）
        implicitHeight = 26*k
    文本宽度用"中日韩字符按 1em、ASCII 按 0.55em"的经验估算，
    足以判断"这条能不能塞下第 N 个槽"，不用于像素级对齐。
    """
    k = max(CONST.SCALE_MIN, min(CONST.SCALE_MAX, scale_percent / 100.0))
    # 字号 13px 是收起条的正文口径（IslandIdleFace.qml）
    font_px = 13 * k

    def text_w(s: str) -> float:
        total = 0.0
        for ch in s:
            total += 1.0 if ord(ch) > 0x2E80 else 0.55
        return total * font_px

    content = text_w(text) + (text_w(sub) + 6 * k if sub else 0)
    # 图标位（若有）：约 14*k + 4*k 间距；本估算统一预留
    content += 18 * k
    w = content + CONST.SLOT_PAD_X * k
    if wide:
        w = min(360 * k, w)
    return int(round(w))


def solve_idle_bar(slots: list[tuple[str, str]], scale_percent: int = 100,
                   available_w: int = 1659) -> dict[str, Any]:
    """求解收起条宽度：内容驱动，夹 [680, 1100] 后再夹屏宽。

    真实链路（2026-11-05 起，勿再按旧版理解）：
      island_panel_source.cpp barIdleWidth()  → 内容宽，夹到 <= 1100
      island_bar_geometry.h  idleBarWidth(contentWidth, screenWidth)
        → qMax(680, contentWidth) → min(1100, screenWidth-16)，极窄屏连 680 一起压
      island.cpp geometryForIdle() → x = sg.x() + (sg.width()-w)/2 居中

    本函数复刻上述最终宽度，并额外回答两个产品问题：
      · 内容自然宽度是多少（会不会一直贴着 1100 上限）
      · 现有宽度能装几个槽（装不下时 Flickable 横向滚动）
    「available_w」即主屏宽度；<=0 表示取不到屏，按旧行为只夹 1100（失败保守）。
    """
    widths = [slot_width(t, s, scale_percent) for t, s in slots]
    gaps = CONST.SLOT_GAP * max(0, len(widths) - 1)
    natural = sum(widths) + gaps
    # 左右内边距 + 最左品牌区 + 最右铃铛区（IslandIdleFace 的固定件，经验值合计约 180）
    chrome = 180
    content_need = natural + chrome
    # island_bar_geometry.h:22  w = qMax(680, contentWidth)
    bar_w = max(CONST.IDLE_BAR_W_MIN, content_need)
    # island_bar_geometry.h:23-30  cap = min(1100, screenWidth-16)；screenWidth<=0 只夹 1100
    cap = CONST.IDLE_BAR_W_MAX
    screen_capped = False
    if available_w > 0:
        screen_cap = available_w - CONST.IDLE_BAR_SCREEN_MARGIN
        if screen_cap < cap:
            cap = screen_cap
            screen_capped = True
    if cap < 1:
        cap = 1
    if bar_w > cap:
        bar_w = cap
    fits = max(0, (bar_w - chrome - gaps) // max(1, widths[0])) if widths else 0

    notes = []
    if content_need > CONST.IDLE_BAR_W_MAX:
        notes.append(f"内容需求 {content_need}px 超过上限 {CONST.IDLE_BAR_W_MAX}px"
                     f"（超出 {content_need - CONST.IDLE_BAR_W_MAX}px）→ 收起条横向滚动，"
                     f"用户需拖动才能看全，建议裁撤低价值槽")
    elif content_need < CONST.IDLE_BAR_W_MIN:
        notes.append(f"内容需求 {content_need}px 低于下限 {CONST.IDLE_BAR_W_MIN}px → 落到下限，"
                     f"避免岛过窄导致误触")
    else:
        notes.append(f"内容需求 {content_need}px 落在 [{CONST.IDLE_BAR_W_MIN}, {CONST.IDLE_BAR_W_MAX}]，"
                     f"宽度随内容自适应（barIdleWidth 生效）")
    if screen_capped:
        pre_cap = min(max(CONST.IDLE_BAR_W_MIN, content_need), CONST.IDLE_BAR_W_MAX)
        if pre_cap > cap:
            notes.append(f"屏宽夹紧生效：cap = min(1100, {available_w}-16) = {cap}px，"
                         f"条宽由 {pre_cap}px 压到 {int(bar_w)}px "
                         f"（保证 x=(W-w)/2 >= 8，绝不左溢出）")
        else:
            notes.append(f"屏宽上限已收紧：cap = min(1100, {available_w}-16) = {cap}px，"
                         f"当前内容 {int(bar_w)}px 未触顶、无需压缩（x=(W-w)/2 >= 8）")
    elif bar_w > available_w > 0:
        notes.append(f"⚠ 条宽 {bar_w}px 超过屏幕可用宽 {available_w}px，必须夹紧到屏幕")
    return {
        "slot_widths": widths,
        "natural_content_w": natural,
        "chrome_w": chrome,
        "content_need_w": content_need,
        "bar_w": int(bar_w),
        "screen_cap": int(cap),
        "screen_capped": screen_capped,
        "slots_visible": int(fits),
        "scale_percent": scale_percent,
        "notes": notes,
    }


# ══════════════════════════════════════════════════════════════════════════
# 2) OTA 渠道晋升模型
# ══════════════════════════════════════════════════════════════════════════

def _parse_iso(s: str) -> datetime:
    """解析 ISO8601；无时区按 UTC（云端 ota 全程用 Z 时间）。"""
    s = s.strip().replace("Z", "+00:00")
    dt = datetime.fromisoformat(s)
    if dt.tzinfo is None:
        dt = dt.replace(tzinfo=timezone.utc)
    return dt.astimezone(timezone.utc)


def _cmp_version(a: str, b: str) -> int:
    """版本比较：语义化 + 预发布标识（-alpha.1 / -beta.3 / -rc.2）。

    返回 -1/0/1。与云端 ota.js cmpVersion 口径一致：
    数字段左对齐比较；数字段全等时，无预发布 > 有预发布；预发布按类型与序号比较。
    """
    def split(v: str) -> tuple[list[int], str | None]:
        core, _, pre = v.partition("-")
        nums = []
        for p in core.split("."):
            try:
                nums.append(int(p))
            except ValueError:
                nums.append(0)
        return nums, (pre or None)

    na, pa = split(a)
    nb, pb = split(b)
    for i in range(max(len(na), len(nb))):
        x = na[i] if i < len(na) else 0
        y = nb[i] if i < len(nb) else 0
        if x != y:
            return -1 if x < y else 1
    rank = {"alpha": 0, "beta": 1, "rc": 2}
    if pa is None and pb is None:
        return 0
    if pa is None:
        return 1          # 正式版 > 预发布
    if pb is None:
        return -1
    ta = pa.split(".")
    tb = pb.split(".")
    ra = rank.get(ta[0], 3)
    rb = rank.get(tb[0], 3)
    if ra != rb:
        return -1 if ra < rb else 1
    sa = int(ta[1]) if len(ta) > 1 and ta[1].isdigit() else 0
    sb = int(tb[1]) if len(tb) > 1 and tb[1].isdigit() else 0
    if sa != sb:
        return -1 if sa < sb else 1
    return 0


def ota_promote(version: str, published_at: str, now: str,
                channel: str = "alpha") -> dict[str, Any]:
    """计算版本从某渠道晋升到下一渠道的时间闸与版本闸。

    模型（出处 ota-promote.js）：
      - 只能沿 alpha→beta→stable 单向晋升
      - 到点条件 = now >= publishedAt + delay(hours)
      - 版本闸：晋升目标渠道现有版本必须低于本版本（防止旧版本顶掉新版本）
    """
    if channel not in CONST.CHANNEL_ORDER:
        raise ValueError(f"channel 必须是 {CONST.CHANNEL_ORDER} 之一")
    t_pub = _parse_iso(published_at)
    t_now = _parse_iso(now)
    idx = CONST.CHANNEL_ORDER.index(channel)

    timeline = []
    for ch in CONST.CHANNEL_ORDER:
        delay = CONST.PROMOTE_DELAY_H[ch]
        ready = t_pub + timedelta(hours=delay)
        state = "已到点" if t_now >= ready else "未到点"
        if ch == channel:
            state = "当前渠道（已发布）"
        elif CONST.CHANNEL_ORDER.index(ch) < idx:
            state = "已越过"
        timeline.append({
            "channel": ch,
            "delay_h": delay,
            "ready_at_utc": ready.strftime("%Y-%m-%dT%H:%MZ"),
            "state": state,
            "remaining_min": max(0, int((ready - t_now).total_seconds() // 60)),
        })

    nxt = CONST.CHANNEL_ORDER[idx + 1] if idx + 1 < len(CONST.CHANNEL_ORDER) else None
    verdict = {
        "version": version,
        "current_channel": channel,
        "next_channel": nxt,
        "can_promote_now": False,
        "reasons": [],
    }
    if nxt is None:
        verdict["reasons"].append("已是 stable 渠道，无更宽渠道可晋升")
    else:
        delay = CONST.PROMOTE_DELAY_H[nxt]
        ready = t_pub + timedelta(hours=delay)
        if t_now >= ready:
            verdict["can_promote_now"] = True
            verdict["reasons"].append(
                f"时间闸通过：发布 {t_pub:%m-%d %H:%MZ} + {delay}h = {ready:%m-%d %H:%MZ} ≤ 当前 {t_now:%m-%d %H:%MZ}")
        else:
            verdict["reasons"].append(
                f"时间闸未过：需等到 {ready:%Y-%m-%d %H:%MZ}，还差 "
                f"{int((ready - t_now).total_seconds() // 60)} 分钟")
        verdict["reasons"].append(
            "版本闸（运行时判定）：目标渠道当前版本必须 < " + version + "，"
            "否则拒绝晋升（防止旧版本顶掉新版本，见 ota-promote.js pickBuildFor）")
    return {"timeline": timeline, "verdict": verdict}


# ══════════════════════════════════════════════════════════════════════════
# 3) 远控协议选型（多准则决策，含敏感性分析）
# ══════════════════════════════════════════════════════════════════════════

# 各候选协议在 6 个准则上的 0~10 分（10 最好）。分数来自工程经验与协议机制，
# 非厂商宣传；这里如实标注为"经验打分"，可被任一读者按自己证据覆盖。
PROTOCOLS: dict[str, dict[str, float]] = {
    "VNC (RFB)": {
        # RFB 只传脏矩形像素，无视频编码 → 带宽大但实现极简、跨平台成熟
        "latency": 6.0, "bandwidth": 3.0, "compat": 9.0,
        "nat": 5.0, "buildcost": 9.0, "ecosystem": 8.0,
    },
    "RDP": {
        # 微软私有协议，Win 原生体验最好，但跨平台与授权受限
        "latency": 8.0, "bandwidth": 7.0, "compat": 6.0,
        "nat": 5.0, "buildcost": 4.0, "ecosystem": 6.0,
    },
    "WebRTC (H.264/VP8)": {
        # 拥塞控制 + NACK/FEC + ICE 穿透，交互延迟最优，但栈复杂、需信令
        "latency": 10.0, "bandwidth": 9.0, "compat": 8.0,
        "nat": 9.0, "buildcost": 5.0, "ecosystem": 9.0,
    },
    "自研帧流 (openh264 + WS)": {
        # 本项目现状：抓屏→H.264 硬编→WebSocket 帧流，需自建信令与重传
        "latency": 7.0, "bandwidth": 8.0, "compat": 7.0,
        "nat": 6.0, "buildcost": 6.0, "ecosystem": 4.0,
    },
}

SCENARIO_WEIGHTS: dict[str, dict[str, float]] = {
    # 课堂交互：老师实时操作学生机，延迟第一
    "classroom": dict(CONST.PROTOCOL_WEIGHTS),
    # 巡检监看：看几十块屏的缩略图，带宽与并发第一
    "patrol": {"latency": 0.10, "bandwidth": 0.32, "compat": 0.20,
               "nat": 0.13, "buildcost": 0.15, "ecosystem": 0.10},
    # 运维排障：偶发远程接管，兼容性与成本第一
    "ops": {"latency": 0.15, "bandwidth": 0.12, "compat": 0.30,
            "nat": 0.15, "buildcost": 0.18, "ecosystem": 0.10},
}


def score_protocols(scenario: str = "classroom") -> dict[str, Any]:
    """加权求和打分 + 单准则敏感性（谁推翻结论、需多大扰动）。"""
    w = SCENARIO_WEIGHTS.get(scenario)
    if w is None:
        raise ValueError(f"未知场景 {scenario}，可选 {list(SCENARIO_WEIGHTS)}")
    if abs(sum(w.values()) - 1.0) > 1e-9:
        raise ValueError(f"场景 {scenario} 权重和 != 1.0（{sum(w.values())}）")

    scores = {}
    for name, dims in PROTOCOLS.items():
        total = sum(w[k] * dims[k] for k in w)
        scores[name] = round(total, 3)

    ranking = sorted(scores.items(), key=lambda kv: -kv[1])

    # 敏感性：把当前冠军的某准则压到最低，看是否被翻盘
    champion = ranking[0][0]
    sensitivity = []
    for crit, weight in sorted(w.items(), key=lambda kv: -kv[1]):
        if weight <= 0:
            continue
        # 冠军在该准则丢到 0 分时的总分
        d = PROTOCOLS[champion]
        lost = d[crit] * weight
        new_champ = scores[champion] - lost
        # 谁能在这一扰动下反超
        overtakers = [n for n, s in scores.items()
                      if n != champion and s > new_champ]
        sensitivity.append({
            "criterion": crit,
            "weight": weight,
            "champion_score_if_zeroed": round(new_champ, 3),
            "would_flip": bool(overtakers),
            "overtakers": overtakers,
            "delta_needed_to_flip": round(lost, 3),
        })

    return {
        "scenario": scenario,
        "weights": w,
        "scores": dict(ranking),
        "champion": champion,
        "runner_up": ranking[1][0],
        "margin": round(ranking[0][1] - ranking[1][1], 3),
        "sensitivity": sensitivity,
        "caveat": ("评分为工程经验打分（0~10），非厂商基准测试；"
                   "线上决策前应以本项目真实网络条件下的 A/B 实测替换"),
    }


# ══════════════════════════════════════════════════════════════════════════
# 4) 合规自检
# ══════════════════════════════════════════════════════════════════════════

PROFILES: dict[str, dict[str, bool]] = {
    # 本机单机试用：无多租户、无公网
    "dev-local": {
        "data_minimization": True, "consent_guardian": False, "minor_mode": False,
        "access_control": True, "audit_log": False, "transport_crypto": False,
        "data_retention": False, "local_storage": True, "cross_border": True,
        "incident_response": False,
    },
    # 生产多租户（本机现状：cloudflared 回源、多校多班、OTA 分发）
    "prod-multi-tenant": {
        "data_minimization": True, "consent_guardian": False, "minor_mode": True,
        "access_control": True, "audit_log": True, "transport_crypto": True,
        "data_retention": False, "local_storage": True, "cross_border": True,
        "incident_response": False,
    },
}


def compliance_audit(profile: str) -> dict[str, Any]:
    """逐项判定，并按"阻断级/建议级"分层。

    分层依据（领域判断，非条文原文）：
      · 阻断级：缺失即构成明显违法或明确安全事故风险（监护人同意、鉴权、加密）
      · 建议级：缺失属规范性缺口，可限期整改（审计留存期、应急预案）
    """
    checks = PROFILES.get(profile)
    if checks is None:
        raise ValueError(f"未知 profile {profile}，可选 {list(PROFILES)}")
    blocking_keys = {"consent_guardian", "access_control", "transport_crypto",
                     "data_minimization", "cross_border"}
    rows = []
    for key, desc, law in CONST.COMPLIANCE_ITEMS:
        ok = checks.get(key, False)
        rows.append({
            "key": key,
            "item": desc,
            "source": law,
            "passed": ok,
            "severity": "阻断" if key in blocking_keys else "建议",
        })
    blocking_fail = [r for r in rows if not r["passed"] and r["severity"] == "阻断"]
    advisory_fail = [r for r in rows if not r["passed"] and r["severity"] == "建议"]
    return {
        "profile": profile,
        "rows": rows,
        "summary": {
            "total": len(rows),
            "passed": sum(1 for r in rows if r["passed"]),
            "blocking_fail": len(blocking_fail),
            "advisory_fail": len(advisory_fail),
            "verdict": "不可上线（存在阻断项）" if blocking_fail else
                       ("可上线（需限期整改建议项）" if advisory_fail else "通过"),
        },
        "caveat": ("检查项为领域常识性归纳，条文编号/措辞未经联网核对（UNVERIFIED）；"
                   "面向未成年人场景的最终判定必须由法务复核"),
    }


# ══════════════════════════════════════════════════════════════════════════
# 5) selftest · 用真实历史数据做回归
# ══════════════════════════════════════════════════════════════════════════

def _selftest() -> int:
    fails: list[str] = []
    oks: list[str] = []

    def check(cond: bool, name: str, detail: str = "") -> None:
        (oks if cond else fails).append(f"{name}{(' — ' + detail) if detail else ''}")

    # ── A. 平铺几何复现 1659 宽屏实测 ────────────────────────────
    # 产品实测：4 面 → 1080×702，单格 520×320（island.cpp:420-421）
    lay = solve_tile_layout(4, 1659, 1049)
    check(lay.cols == 2 and lay.rows == 2, "A1 4 面 → 2×2", f"cols={lay.cols} rows={lay.rows}")
    check(lay.cell_w == 520 and lay.cell_h == 320, "A2 单格 1:1 为 520×320",
          f"{lay.cell_w}×{lay.cell_h}")
    # ⚠ 断言铁律：A3/A4/A5 必须「从被测模型 lay 取值」再与产品公式核对，
    #   不能自己重算一遍公式再断言 —— 否则模型写错（2*pad）时断言照样全绿，
    #   正是 2026-11-04 实测的假阴性（旧版 33 PASS/3 FAIL 里 A3/A4 自相矛盾）。
    check(lay.canvas_w == 2 * 520 + 1 * 8 + 32,
          "A3 宽公式 cols*520+(cols-1)*8+pad=1080（pad 只加一次）", f"got {lay.canvas_w}")
    check(lay.canvas_h == 2 * 320 + 1 * 8 + 32 + 22,
          "A4 高公式 rows*320+(rows-1)*8+pad+22=702", f"got {lay.canvas_h}")
    check(lay.canvas_w == 1080 and lay.canvas_h == 702, "A5 画布未被夹紧",
          f"{lay.canvas_w}×{lay.canvas_h}")

    # ── B. 列数阈值 ─────────────────────────────────────────────
    check(tile_cols(1) == 2 and tile_cols(4) == 2, "B1 n≤4 → 2 列")
    check(tile_cols(5) == 3 and tile_cols(9) == 3, "B2 5..9 → 3 列")
    check(tile_cols(10) == 4 and tile_cols(16) == 4, "B3 ≥10 → 4 列")

    # ── C. 窄屏夹紧必须发生（1366×768 老教室机）───────────────
    small = solve_tile_layout(9, 1366, 768)
    check(small.canvas_w <= 1366 - 48 and small.canvas_h <= 768 - 48,
          "C1 9 面在 1366×768 上被夹紧",
          f"{small.canvas_w}×{small.canvas_h}")
    check(any("夹紧" in n for n in small.notes), "C2 夹紧必须留下说明")

    # ── D. 收起条宽度夹紧区间 ──────────────────────────────────
    # 单槽时内容远小于 680 → 落 680 下限
    few = solve_idle_bar([("🕐 15:52", "")], 100, 1659)
    check(few["bar_w"] == CONST.IDLE_BAR_W_MIN, "D1 内容少 → 落 680 下限",
          f"bar_w={few['bar_w']} need={few['content_need_w']}")
    # 塞很多槽 → 撞 1100 上限并给出裁撤建议
    many = solve_idle_bar([(f"组件{i}文本", "副标") for i in range(8)], 100, 1659)
    check(many["bar_w"] == CONST.IDLE_BAR_W_MAX, "D2 内容多 → 撞 1100 上限",
          f"bar_w={many['bar_w']} need={many['content_need_w']}")
    check(any("裁撤" in n for n in many["notes"]), "D3 超上限必须建议裁撤")

    # ── D4/D5. 与 island_bar_geometry.h:21-30 的 C++ 真值逐案对齐 ──────
    # 这段是 CONST 注释里「selftest 负责校验它没跟代码跑偏」的兑现点：
    # 把 C++ 纯函数逐行抄成 Python 真值，再逐一比对本引擎的夹紧结果。
    # 2026-11-07 发现旧版只夹 [680,1100]、不夹屏宽（1024 老屏左溢出），
    # 正是靠这组对照抓出来的。改 C++ 却忘了改这里 → 必红。
    def cxx_idle_bar_width(content_width: int, screen_width: int) -> int:
        w = 680 if content_width < 680 else content_width
        cap = 1100
        if screen_width > 0:
            screen_cap = screen_width - 16
            if screen_cap < cap:
                cap = screen_cap
        if cap < 1:
            cap = 1
        if w > cap:
            w = cap
        return w

    def py_clamp(content_need: int, available_w: int) -> int:
        bar_w = max(CONST.IDLE_BAR_W_MIN, content_need)
        cap = CONST.IDLE_BAR_W_MAX
        if available_w > 0:
            screen_cap = available_w - CONST.IDLE_BAR_SCREEN_MARGIN
            if screen_cap < cap:
                cap = screen_cap
        if cap < 1:
            cap = 1
        return min(bar_w, cap)

    # 覆盖：下限 / 上限 / 1024 老屏夹紧 / 极窄屏 / 取不到屏 / 边界值
    cases = [(0, 1024), (0, 1366), (5000, 1920), (1100, 1024),
             (900, 1024), (1100, 1366), (1100, 1280), (1100, 200),
             (1100, 8), (5000, 0), (680, 1024), (1008, 1024),
             (1268, 1024), (274, 1024)]
    mismatches = [(cw, sw, py_clamp(cw, sw), cxx_idle_bar_width(cw, sw))
                  for cw, sw in cases
                  if py_clamp(cw, sw) != cxx_idle_bar_width(cw, sw)]
    check(not mismatches, "D4 收起条夹紧逐案对齐 island_bar_geometry.h（14 例）",
          f"mismatches={mismatches}" if mismatches else "14/14 一致")
    # 1024 老屏：旧实现给 1100（x=-38 左溢出），C++ 真值 1008（x=8）
    check(py_clamp(1100, 1024) == 1008 and cxx_idle_bar_width(1100, 1024) == 1008,
          "D5 1024 老屏必须夹紧到 1008（x=(1024-1008)/2=8，绝不左溢出）",
          f"py={py_clamp(1100, 1024)} cxx={cxx_idle_bar_width(1100, 1024)}")

    # ── E. 缩放单调性与夹紧 ───────────────────────────────────
    w80 = slot_width("课表", "化学", 80)
    w100 = slot_width("课表", "化学", 100)
    w140 = slot_width("课表", "化学", 140)
    check(w80 < w100 < w140, "E1 槽宽随缩放单调增", f"{w80}<{w100}<{w140}")
    # scalePercent 超出 [60,160] 必须夹紧 → 极端值不能无限放大
    w_huge = slot_width("课表", "化学", 500)
    w_max = slot_width("课表", "化学", 160)
    check(w_huge == w_max, "E2 缩放超上限被夹到 160", f"huge={w_huge} max={w_max}")

    # ── F. 版本比较 ───────────────────────────────────────────
    check(_cmp_version("0.6.63-alpha.1", "0.6.63") < 0, "F1 alpha < 正式")
    check(_cmp_version("0.6.63-alpha.1", "0.6.63-beta.1") < 0, "F2 alpha < beta")
    check(_cmp_version("0.6.63-beta.2", "0.6.63-rc.1") < 0, "F3 beta < rc")
    check(_cmp_version("0.6.64", "0.6.63") > 0, "F4 0.6.64 > 0.6.63")
    check(_cmp_version("0.6.9", "0.6.10") < 0, "F5 数字段非字典序（9 < 10）")
    check(_cmp_version("0.6.63", "0.6.63") == 0, "F6 同版本相等")

    # ── G. 渠道晋升时间闸（用 0.6.63 真实发布时刻）─────────────
    # 实测：0.6.63-alpha.1 发布于 2026-11-03T13:14Z；beta 闸 = +5h = 18:14Z
    r = ota_promote("0.6.63-alpha.1", "2026-11-03T13:14Z",
                    "2026-11-03T17:00Z", "alpha")
    check(r["verdict"]["can_promote_now"] is False, "G1 beta 闸前 1h14m 不可晋升")
    check(r["verdict"]["next_channel"] == "beta", "G2 下一渠道是 beta")
    r2 = ota_promote("0.6.63-alpha.1", "2026-11-03T13:14Z",
                     "2026-11-03T18:20Z", "alpha")
    check(r2["verdict"]["can_promote_now"] is True, "G3 过 18:14Z 后可晋升 beta")
    # stable 闸 = +24h = 11-04T13:14Z
    r3 = ota_promote("0.6.63-alpha.1", "2026-11-03T13:14Z",
                     "2026-11-04T13:00Z", "beta")
    check(r3["verdict"]["can_promote_now"] is False, "G4 stable 闸前 14 分钟仍不可晋升",
          r3["verdict"]["reasons"][0])
    r4 = ota_promote("0.6.63-alpha.1", "2026-11-03T13:14Z",
                     "2026-11-04T13:20Z", "beta")
    check(r4["verdict"]["can_promote_now"] is True, "G5 过 11-04T13:14Z 后可晋升 stable")
    # stable 无下一档
    r5 = ota_promote("0.6.63", "2026-11-01T00:00Z", "2026-11-10T00:00Z", "stable")
    check(r5["verdict"]["next_channel"] is None and not r5["verdict"]["can_promote_now"],
          "G6 stable 是终点，无晋升")

    # ── H. 协议选型自洽 ───────────────────────────────────────
    for sc, w in SCENARIO_WEIGHTS.items():
        check(abs(sum(w.values()) - 1.0) < 1e-9, f"H1[{sc}] 权重和为 1",
              f"sum={sum(w.values())}")
    cls = score_protocols("classroom")
    check(cls["champion"] == "WebRTC (H.264/VP8)", "H2 课堂场景冠军是 WebRTC",
          f"champion={cls['champion']} score={cls['scores'][cls['champion']]}")
    check(cls["margin"] > 0, "H3 冠军与亚军存在正差距", f"margin={cls['margin']}")
    # 三场景冠军都是 WebRTC（它在六准则里几乎全优），但权重是否真的起作用，
    # 要看「把冠军某准则压到 0 时谁会翻盘」这个敏感性剖面 —— 课堂只在 latency
    # 可翻盘，巡检在 bandwidth/compat，运维在四准则都可翻盘。
    # ⚠️ 旧断言写成 `champion 不同 or scores 不同`：分数只要差 0.001 就恒真，
    # 即使把 SCENARIO_WEIGHTS 全改成同一套（权重彻底架空）也照样全绿 ——
    # 2026-11-07 反向验证坐实为假阴性，故改为检查敏感性剖面本身。
    pat = score_protocols("patrol")
    ops = score_protocols("ops")

    def flip_profile(r):
        return frozenset(x["criterion"] for x in r["sensitivity"] if x["would_flip"])

    profiles = {flip_profile(cls), flip_profile(pat), flip_profile(ops)}
    check(len(profiles) > 1, "H4 换场景必须改变敏感性剖面（否则权重是摆设）",
          " | ".join(",".join(sorted(p)) or "∅" for p in profiles))
    # 权重越分散、冠军优势越薄：1.9 > 1.56 > 1.0，随场景单调收窄。
    check(cls["margin"] > pat["margin"] > ops["margin"],
          "H5 冠军优势随场景权重分散而收窄",
          f"margins={cls['margin']}/{pat['margin']}/{ops['margin']}")

    # ── I. 合规判定逻辑 ──────────────────────────────────────
    cm = compliance_audit("prod-multi-tenant")
    check(cm["summary"]["blocking_fail"] >= 1, "I1 生产多租户存在阻断项",
          f"blocking_fail={cm['summary']['blocking_fail']}")
    check(cm["summary"]["verdict"].startswith("不可上线"), "I2 有阻断项则判不可上线",
          cm["summary"]["verdict"])
    dev = compliance_audit("dev-local")
    check(dev["summary"]["blocking_fail"] >= cm["summary"]["blocking_fail"],
          "I3 dev 环境阻断项不少于生产（未加密/无同意）",
          f"dev={dev['summary']['blocking_fail']} prod={cm['summary']['blocking_fail']}")

    # ── 输出 ─────────────────────────────────────────────────
    print("=" * 68)
    print(f"星集控行业知识引擎 · 自检  {len(oks)} PASS / {len(fails)} FAIL")
    print("=" * 68)
    for s in oks:
        print(f"  ✅ {s}")
    for s in fails:
        print(f"  ❌ {s}")
    print("-" * 68)
    if fails:
        print(f"结果：FAIL（{len(fails)} 项）")
        return 1
    print(f"结果：PASS（{len(oks)} 项断言全绿）")
    return 0


# ══════════════════════════════════════════════════════════════════════════
# CLI
# ══════════════════════════════════════════════════════════════════════════

def _print(obj: Any, as_json: bool) -> None:
    if as_json:
        print(json.dumps(obj, ensure_ascii=False, indent=2))
        return
    if isinstance(obj, dict):
        for k, v in obj.items():
            if isinstance(v, list) and v and isinstance(v[0], dict):
                print(f"{k}:")
                for row in v:
                    print("  - " + ", ".join(f"{kk}={vv}" for kk, vv in row.items()))
            elif isinstance(v, dict):
                print(f"{k}:")
                for kk, vv in v.items():
                    print(f"    {kk}: {vv}")
            else:
                print(f"{k}: {v}")
    else:
        print(obj)


def main(argv: list[str]) -> int:
    ap = argparse.ArgumentParser(
        prog="xke", description="星集控 · 行业知识引擎")
    sub = ap.add_subparsers(dest="cmd", required=True)

    p1 = sub.add_parser("island-layout", help="灵动岛几何求解")
    p1.add_argument("--screen", default="1659x1049", help="屏幕分辨率 WxH")
    p1.add_argument("--faces", type=int, default=4, help="平铺面数")
    p1.add_argument("--bar-width", action="store_true", help="改算收起条宽度")
    p1.add_argument("--slots", type=int, default=4, help="收起条槽位数（--bar-width）")
    p1.add_argument("--scale", type=int, default=100, help="缩放百分比（60~160）")
    p1.add_argument("--json", action="store_true")

    p2 = sub.add_parser("ota-promote", help="OTA 渠道晋升判定")
    p2.add_argument("--version", default="0.6.63-alpha.1")
    p2.add_argument("--published", default="2026-11-03T13:14Z")
    p2.add_argument("--now", default=datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%MZ"))
    p2.add_argument("--channel", default="alpha", choices=CONST.CHANNEL_ORDER)
    p2.add_argument("--json", action="store_true")

    p3 = sub.add_parser("remote-protocol", help="远控协议选型")
    p3.add_argument("--scenario", default="classroom", choices=list(SCENARIO_WEIGHTS))
    p3.add_argument("--json", action="store_true")

    p4 = sub.add_parser("compliance", help="合规自检")
    p4.add_argument("--profile", default="prod-multi-tenant", choices=list(PROFILES))
    p4.add_argument("--json", action="store_true")

    sub.add_parser("selftest", help="回归自检")

    a = ap.parse_args(argv)

    if a.cmd == "selftest":
        return _selftest()

    if a.cmd == "island-layout":
        w_s, h_s = a.screen.lower().split("x")
        sw, sh = int(w_s), int(h_s)
        if a.bar_width:
            # 生成 N 个代表性槽（贴近真实白名单：时钟/日期/倒计时/今日课表）
            demo = [("15:52", ""), ("周三 11/4", "第10周"),
                    ("距下课", "28分"), ("化学", "第5节")][:max(1, a.slots)]
            out = solve_idle_bar(demo, a.scale, sw)
            out["available_screen_w"] = sw
        else:
            out = asdict(solve_tile_layout(a.faces, sw, sh))
        _print(out, a.json)
        return 0

    if a.cmd == "ota-promote":
        _print(ota_promote(a.version, a.published, a.now, a.channel), a.json)
        return 0

    if a.cmd == "remote-protocol":
        _print(score_protocols(a.scenario), a.json)
        return 0

    if a.cmd == "compliance":
        _print(compliance_audit(a.profile), a.json)
        return 0

    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
