# 迁移 SOP · VoiceHub 从 Vercel 迁到 control 服务器 · 2026-10-22

> ## ‼️ 状态：已搁置（2026-10-22 23:57 用户拍板）
> 用户决定：**不迁移、不抢救 Vercel 云数据、维持现状**。本 SOP 暂不执行。
> - 远端 `voicehub.245959623.xyz` 因 Vercel 账号欠费持续 `DEPLOYMENT_DISABLED`（402）；生产数据留在该云数据库，**用户认定数据无所谓**。
> - 因此：拖拽排序写接口（已推 `fork/main` a2f1d17）在远端**暂时没有宿主可上线**；真实教室联动仍处「代码完成、远端未铺」状态。
> - 若日后需重启迁移，本 SOP 内容仍有效，前提依赖（0a/0b/0c）重新收集即可。

---

> 决策：远端 `voicehub.245959623.xyz` 在 Vercel，因账号欠费 `DEPLOYMENT_DISABLED`（402）。
> 生产数据在 Vercel 云 DB（本机 Postgres 仅为 dev 夹具，已查实：User=1/Semester=1/Schedule=1/Song=4、无 School/Class 表）。
> 路线 B：迁到已在付费、公网可达的 `control.245959623.xyz`，DNS 一切全网生效，**班级 agent 无需逐台改**（仍指向同一域名）。

---

## 0. 前置依赖（待用户提供，WorkBuddy 无法代做）

| # | 需要 | 为什么 | 谁做 |
|---|------|--------|------|
| 0a | **Vercel 云 DB 备份（dump）** | 数据目前只在 Vercel 云，欠费有清空风险；必须先捞出 | 用户（Vercel/Neon 控制台导出，或临时结清后 `pg_dump`） |
| 0b | **控制服务器访问 + OS** | 要登陆部署；推断为 Linux，需确认 Node/Postgres/反代现状 | 用户（SSH user@host、OS、已有运行时版本） |
| 0c | **DNS 管理权** | `voicehub.245959623.xyz` 需改 A/AAAA 指向控制服务器 IP | 用户（域名解析控制台） |

> 第 0a 步**优先级最高**：Vercel 欠费拖久了数据库会被 purge，届时只能从本机 dev 夹具（1 条排期）重建，生产数据永久丢失。

---

## 1. 迁移步骤

### Phase 0 — 数据抢救（最高优先，用户执行）
- 进 Vercel/Neon 控制台导出 VoiceHub 的 Postgres（Neon 一键 export，或临时结清账单让服务起来后 `pg_dump $DATABASE_URL > voicehub_prod.dump`）。
- 校验：导出里 `Schedule / User / api_keys / Song / Semester` 行数合理（应远大于本机夹具的 1/1/3/4/1）。

### Phase 1 — 控制服务器准备（待 0b）
- 确认 Node ≥ 18（Nuxt 4 需 18+，建议 20/22）、Postgres 可用（复用现有实例或新建 `voicehub` 库）、反代（nginx/caddy）可用。
- 建部署目录（如 `/opt/voicehub`），拉 `voicehub_ref` 并 `git checkout a2f1d17`（fork/main，已含写接口 + `grant-schedules-write.sql`）。

### Phase 2 — 部署应用
- 在该机 `pnpm install` → `pnpm build`（产出 `.output`）。
- 起服务：`node .output/server/index.mjs`，用 **systemd 或 pm2 守护**，**勿用 `pnpm dev` 上生产**；监听 `127.0.0.1:3000`。
- `.env`：`DATABASE_URL` 指本机/同机 Postgres；`sslmode=disable`（本地）；REDIS 可选（无则内存降级，已验证）。
- 反代：nginx/caddy 将 `voicehub.245959623.xyz` → `127.0.0.1:3000`，终止 TLS。

### Phase 3 — 数据恢复 + 授权
- 新建/清空目标库后：`pg_restore`（或 `psql -f`）从 Phase 0 的 dump 恢复。
- 若 dump 未含最新 schema，跑 `drizzle migrate` 对齐（谨慎，避免与 dump 冲突）。
- 跑 `scripts/grant-schedules-write.sql`（幂等，按 `songs:request` 模式授权受控端 Key）。

### Phase 4 — DNS + TLS（待 0c）
- `voicehub.245959623.xyz` A/AAAA → 控制服务器公网 IP；反代证书自动续期。
- 改前**备份原 Vercel 记录**，便于回滚。

### Phase 5 — 验证 + 全班生效
- `curl https://voicehub.245959623.xyz/api/songs/public` 返回数组。
- `POST /api/open/schedules/reorder` 带 Key → `{success:true}`（写接口上线）。
- 班级 agent 因域名不变，**无需逐台改**；DNS 传播后自动连新后端。
- 真机拖一次曲目，看 Snackbar「顺序已保存到 VoiceHub」。

---

## 2. 回滚
- DNS 切回 Vercel（若临时结清仍可用）或保留旧记录；代码 `git revert a2f1d17`。
- 数据：Phase 0 的 dump 即备份，可随时 `pg_restore` 回去。

## 3. 风险
- **数据丢失**：若 Vercel DB 已被 purge，Phase 0 失败 → 只能从本机 dev 夹具重建（仅 1 条排期，生产数据将丢失，需先确认能否接受）。
- **DNS 传播窗口**：切换期间部分教室短暂连不上，建议低峰切换、提前改短 TTL。
- **控制服务器负载**：VoiceHub 与 control 同机，需确认该机余量（VoiceHub 很轻，一般无虞）。

## 4. WorkBuddy 可现在准备的产物（参数化，待填 host/port）
- [ ] 控制服务器部署脚本：`systemd` unit + 构建/启动脚本 + `.env` 模板。
- [ ] DB 恢复 runbook：`pg_restore` + `drizzle migrate` + `grant-schedules-write.sql` 串联。
- 待你给：0b 控制服务器 OS/访问、0a Vercel dump、0c DNS 管理权。
