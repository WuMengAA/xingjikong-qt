# 星集控 · 广播站（.xjk v3）

- **能力**：`broadcast.station`（宿主内编页面，不处理音频）。
- **结构**（对齐 ai-docs 设计稿）：
  - **广播台**：广播端身份（地址 / 连接状态 / 版本）、今日排期、真实播控与回执；顶部「设置」在页内浮层配置。
  - **广播社**：成员登录后按周条切换日期，查看当天排期并上移 / 下移调整顺序；保存失败自动回滚。
- **真实播控**：
  1. 有令牌时先 `GET /api/music/broadcast/authority` 校验 `canBroadcast`，无权限 / 只读 / 校验失败给出 `denyReason` 对应提示并禁用按钮。
  2. 开播 / 下一首先 `POST /api/music/broadcast/queue {songIds}` 同步今日播放单，成功后再 `POST /api/music/broadcast`。
  3. 停止广播直接 `POST /api/music/broadcast {action:"stop"}`，开播切歌与停止均二次确认。
- **广播社**：走云端 `/api/broadcast-club/login`、`/schedules`、`/reorder`（代理 VoiceHub），登录令牌只存本机插件设置；排期用 `requester / requesterClass / playTime / durationSeconds` 真字段展示。
- **配置**（页内设置浮层 → `settings.json`）：
  - `baseUrl`：VoiceHub 地址，默认 `https://music.245959623.xyz`
  - `token`：播控令牌（Bearer Token），留空为严格只读模式
- **回执**：`%LOCALAPPDATA%/Stelarith/plugins/broadcast/receipts.json`（最多 30 条，界面展示最近 6 条）。
- **远端 action**：`broadcast.launch`、`broadcast.status`、`broadcast.refresh`、`broadcast.play`、`broadcast.next`、`broadcast.stop`，由宿主同步返回 `PluginResult.data`（`ok` / `httpStatus` / `message` / `state` / 队列大小）。
- **打包**：`powershell -File scripts/package.ps1` 输出 `dist/broadcast-<version>.xjk`。