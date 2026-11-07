# 自动化：考勤能力构建（云端先行 + 管理端 UI）

## 任务目标
建立考勤能力。分阶段：阶段一云端数据模型+API（先做），阶段二管理端 UI。

## 阶段一状态：✅ 已完成（2026-10-31 10:37 轮）
- 实盘纠偏：云端此前无任何考勤 API（grep attendance/考勤 = 0 命中），旧文档「考勤 API 已就位」是错的。
- 交付：云端 `class_attendance` 表 + `src/class-attendance.js`（纯数据层）+ `class-admin.js` 接线
  （attendance-record/batch/list/range/stats/remove）+ `index.js` 初始化。
- 权限：读=canReadClass，写=canManageMembers，沿用现有人三档角色不另造。
- 验证：node --check 三文件过；regression-class-attendance.mjs 17/17；生产 8788 重启后实测 7/7。
- 提交：cloud `89100a2` + meta 指针 `7f52222`。

## 阶段二状态：⏳ 未做（下一轮）
- 在 Stelarith-viewer-qt/qml/pages/class/ 加考勤面板，遵循 UI 规范（Theme.color.*、App* 组件、单文件≤300 行）。
- 届时验证 viewer 构建 EXIT=0 + 构建树副本 qmllint 无 Error，提交 viewer 仓 + meta 指针。

## 纪律要点（本任务）
- 精确路径 git add；双仓提交（cloud + meta 指针）。注意 meta 仓可能有他人预暂存文件，用 `git commit -- <path>` 只提交 gitlink，不碰无关暂存。
- 生产动作一律受管 Python；云端改代码必须重启（`scripts/_restart_cloud.py`）。
- 提交信息不含反引号。

## 关键落点（供后续会话 grep）
- 数据层：`src/class-attendance.js` —— ATTENDANCE_STATUSES / recordAttendance / batchRecord / listByClassDate / attendanceStats / dropClassAttendance。
- API：`POST /api/class/attendance-{record,batch,list,range,stats,remove}`。
- 考勤绑定本班名单（studentId 或 studentNo 解析，解析不到即拒）。
