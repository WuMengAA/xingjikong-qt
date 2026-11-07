# 星集控 · T10「修内容管理权 fail-open」加减归档（2026-10-03）

> **一句话**：`canManage()` 在条目 `owner` 为空时**默认放行** →
> 实测 `content/docs/` 15 个文件里 **14 个没有 owner**，也就是**任何登录用户都能删掉这 14 个文档**。
> 已修成 fail-closed，并把「管理权」与「列表可见性」两种语义**拆开** —— 否则收紧管理权会连带
> 把「内容编辑看不见无主文档」一起砸掉（修一个洞砸一个功能）。

---

## ① 新增文件

| 路径 | 行数 | 职责 | 与旧实现的差异 |
|---|---|---|---|
| `src/lib/server/can-manage.ts` | 57 | 抽出纯函数 `canManage`（管理权，**fail-closed**）；新增 `canManageOrPublic`（列表可见性） | 旧 `canManage` 在 `api-auth.ts` 里与 `verifyToken` 同文件，而后者 import 了 SvelteKit 的 `$lib` 别名 → **这个纯逻辑无法脱离框架单测**（守护用例写不出来）。抽出后可直接用 node 跑 |
| `_probe/t10-can-manage.mjs` | 66 | T10 验收探针：**16 条断言，其中 9 条是负向** | 新增（原来没有守护用例） |

## ② 修改的既有文件

| 文件 | 改了什么 | 为什么 |
|---|---|---|
| `src/lib/server/api-auth.ts` | 删掉旧 `canManage` 实现，改为 `export { canManage, canManageOrPublic } from "$lib/server/can-manage.js"` | 抽文件后**保持所有调用点不变**（6 处调用零改动） |
| `src/routes/api/docs/+server.ts` | import 增加 `canManageOrPublic`；**列表过滤** `canManage → canManageOrPublic` | 列表是「可见性」不是「管理权」。**该端点的删除校验仍是 `canManage`（已收紧）** |
| `src/routes/api/pages/+server.ts` | 同上 | 同上 |
| `src/routes/api/posts/+server.ts` | 同上 | 同上 |
| `src/routes/api/projects/+server.ts` | 同上 | 同上 |

**没有改**：`api/backup/+server.ts`（仍用 `canManage`，即收紧后普通用户备份不含无主条目）。

## ③ 删除的文件

**无。**

---

## ④ 行为对照表（核心）

| 场景 | 修复前 | 修复后 | 说明 |
|---|---|---|---|
| 站管（`admin` / `owner`）/ 任意条目 | true | true | **不变**（保留站管能力） |
| 普通用户 / **自己的**条目 | true | true | **不变** |
| 普通用户 / **别人的**条目 | false | false | **不变** |
| 未登录 / 任意条目 | false | false | **不变** |
| 🔴 **普通用户 / 无主条目 —— 管理权** | **true** | **false** | **本次收紧，堵的就是这个洞** |
| 普通用户 / 无主条目 —— **列表可见性** | true | **true** | **刻意保持**：否则内容编辑看不到那 14 个文档 |
| 站管 / 无主条目（两个函数） | true | true | 不变 |

### 4.1 为什么必须拆成两个函数

`canManage` 原本被**两种语义**同时使用：

- **写操作校验**（`delete` → `if (!canManage(...)) return 403`）：无主条目应**拒绝**；
- **列表过滤**（`GET` → `filter(p => canManage(...))`）：无主条目若也拒绝，**内容编辑就看不到文档了**（`content/docs/` 14/15 无 owner）。

拆开之后：**堵洞**与**保功能**可以同时成立。

### 4.2 顺带修正的一处口径

新实现里 `owner` 与 `admin` 视为**等价**（原实现只认 `admin`）。
依据：`permissions.ts` 的 `ROLE_LABELS` 里两者都标注为「站长」，且 `admin` 与 `owner` 的 `ROLE_TITLES` 完全一致。
⚠️ 这条**属于行为放宽**（`owner` 现在能管任意内容），已单独记账 —— 与 T12（另有 9 处硬编码 `role === "admin"` 漏掉 `owner`）是同一类问题，T12 会一并收口。

---

## ⑤ 验证证据

```
① 单元探针（含负向）
   node --experimental-strip-types _probe/t10-can-manage.mjs
   → ✅ 16/16 通过    EXIT=0

② 编译验证（改了 5 个文件，必须证明站点仍能构建）
   CODEBUDDY_SAFE_DELETE_ENABLED=0 STELLARITH_BUILD_HEAP_MB=768 RAYON_NUM_THREADS=1 \
     node scripts/release-site.mjs build
   → [2026-10-03 12:23:09] 构建成功（exit=0，旁路产物完整）

③ 运行时烟测（旁路产物 build.next 起在 8099，线上 8090 全程未动）
   GET /api/docs            （无 cookie） → HTTP 200  size=2  body=[]
   GET /api/docs?action=tags             → ["AI","API","Agent",…] 共 12 个（端点活着）
   服务日志                              → 无 error / cannot / undefined
   → 无 cookie 返回空数组而非 500，说明 canManageOrPublic 的 re-export 在运行时可正常调用
```

## ⑥ 明确**没验证**的部分

1. **没做真实登录态的端到端删除验证** —— 要证明「普通用户删无主文档 → 403」，得用真 token 删一个**真文档**；我不拿真内容做破坏性验证。
   所以：**探针只证明了函数逻辑，没证明「端点接线后的完整链路」**（接线由构建 + 烟测间接证明）。
2. **没上线** —— 改动在 `build.next`，线上 8090 仍是旧代码。要生效需跑 `switch`（属对外发布，等批准）。
3. **没实测 `api/backup` 的影响** —— 它仍用 `canManage`（收紧），理论影响是「普通用户备份不再包含无主条目」，未验证。
4. **没跑 `svelte-check`**（本机内存跑不动），用构建代替静态检查。
5. **同文件里的 T12 问题没动** —— `docs/+server.ts` 的 `save`/`reorder` 仍有 `user.role !== "admin"`（漏 `owner`），属 T12 范围，本单**刻意不碰**（一单只做一件事）。

## ⑦ 站点工作区提示

改动的 5 个文件 + 新增的 2 个文件，都是**本次自建**的；
工作区原有的其它未提交改动**一个字没碰**（按 Q2「不值得单独搞」的口径，我只保证自己这批可辨认）。
