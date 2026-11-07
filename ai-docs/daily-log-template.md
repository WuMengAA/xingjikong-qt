# {{date}} · {{批次主题}}

> 开工前必做（便签墙不是闸：不查不会拦你，但会撞车）：
> 1. `git -C <你的工程> status --short` 看有没有别人未提交的改动
> 2. `find <你的工程>/src -newermt '-15 minutes' -type f` 看最近 15 分钟有没有人在写
> 3. `node D:/DeepSeekHarness/workbuddy-deepseek-workbench/bin/wbds.mjs kickoff xingjikong`
>    → 列出 `shared/project/xingjikong/coordination` 正文（超长头截断，不含尾段）+ projectNotes + counts
> 三处任一有东西 → **先停，问清楚再动**。
> 状态真源仍是指挥台 + `.workbuddy/memory/`，本工作台只放跨线便签与待协商项。

## 主线 / 穿插任务 #1
- **裁决**：
- **根因 / 改法**：
- **验证**：
- **未验证 / 风险**：
- 归档：

## kickoff 记录（开工前）
```text
（贴 kickoff 输出；coordination 正文 + counts）
```

## 收尾
- 提交路径限定（永不 -A）；提交前 `git diff --cached --stat`；探针不入库。
- 交接：更新 `.workbuddy/memory/MEMORY.md`，当日日志放 `.workbuddy/memory/{{date}}.md`。
