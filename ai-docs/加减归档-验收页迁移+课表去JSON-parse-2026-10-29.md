# 加减归档 · 验收页迁移 + 课表去 JSON.parse（2026-10-29）

> 批次：用户点单「任务 A / B / C」+「落盘规范写入 conduct skill」
> 工程：`Stelarith-viewer-qt`（管理端）｜构建 exit 0 ｜门禁 PASS 232/0

## 一句话

A：三个验收页 `git mv` 到 `qml/lab/`。
B：`ClassTimetablePane.qml` 两处 `JSON.parse` 摘除 —— 档案校验收归 C++ 新 `Q_INVOKABLE`，课表 profile 改由信号下发**结构化 `QVariant`**，QML 只消费。
附：conduct skill 增补 §6 开发产物落盘规范。

---

## 一、新增

### `src/class/class_admin.h`
- `#include <QVariant>`（原仅 `<QVariantList>`）。
- `Q_INVOKABLE bool isClassIslandArchive(const QString &text);`
  —— ClassIsland 档案校验：必须**同时**含 `ClassPlans` 与 `TimeLayouts` 且都非 null/undefined。
- 信号签名变更：
  ```cpp
  // 旧
  void timetableLoaded(const QString &classCode, const QString &profileJson, qint64 updatedAt);
  // 新
  void timetableLoaded(const QString &classCode, const QVariant &profile, qint64 updatedAt);
  ```

### `src/class/class_admin.cpp`
- `ClassAdmin::isClassIslandArchive()` 实现：`QJsonDocument::fromJson` → `isObject()` → 双键非空判定。
- `ClassAdmin::timetable()` 发射体重写：
  - 旧：`QJsonDocument(...).toJson(QJsonDocument::Compact)` 转成 **JSON 字符串**再发。
  - 新：`pv.toObject().toVariantMap()` / `pv.toArray().toVariantList()` 直接发**结构化 QVariant**；没排课时发**默认构造的无效 QVariant**。

---

## 二、修改

### `qml/pages/class/ClassTimetablePane.qml`
| 位置 | 旧 | 新 |
|---|---|---|
| `pickProfile()` L77-82 | `JSON.parse(text)` + `doc.ClassPlans && doc.TimeLayouts` 自判 | `a.isClassIslandArchive(text)` |
| `onTimetableLoaded` L103-110 | 收 `profileJson`，`JSON.parse(profileJson)` | 收 `profile`，直接消费 |

### `~/.workbuddy/skills/stelarith-engineering-conduct/SKILL.md`
- 新增 **§6 开发产物落盘规范**（8 类产物落点表 + 「清理需书面授权」）。
- 修正 **§5**：阶段从「专做 skill 沉淀」更新为「2026-10-29 起切回代码执行」。

---

## 三、移动（可恢复）

`git mv` 三个文件（git 记为 `R`，历史保留，反向 `git mv` 即恢复）：

- `qml/MaterialLab.qml` → `qml/lab/MaterialLab.qml`
- `qml/LayoutLab.qml` → `qml/lab/LayoutLab.qml`
- `qml/ComponentCheck.qml` → `qml/lab/ComponentCheck.qml`

**为什么零风险**（先验证再动）：三页**未被任何地方实例化**（只存在于注释引用）、`CMakeLists.txt` **未显式登记**；QML 走 `copy_directory` **递归拷贝**整棵 `qml/`，新子目录自动进产物，无需登记。

---

## 四、行为差异（逐条）

1. **信号第 2 参类型** `QString` → `QVariant`。唯一消费者 `ClassTimetablePane.qml:103`，已同步改；全仓 grep 确认无第二处消费者。
2. **档案校验口径**：原 QML `doc.ClassPlans && doc.TimeLayouts`（真值判定）→ C++ 判「存在且非 undefined/null」，**语义等价**；**刻意不要求 `isArray`**，避免档案版本差异把人挡在门外。
3. **没排课时**：旧 `profileJson` 空串 → `if (!profileJson) { profile=null; return }`；新 无效 QVariant → `p=null; return`，`dayIdx` **不动**。**语义与旧版保持一致**（未擅自改成重置为 0）。

---

## 五、接口迁移对照

| 场景 | 旧（QML 碰 JSON） | 新（C++ 接管） |
|---|---|---|
| 选档案后校验合法性 | QML `JSON.parse(text)` 自判 | `classAdmin.isClassIslandArchive(text)` |
| 课表数据下发 | 信号发 JSON 字符串，QML `JSON.parse` | 信号发 `QVariant`（Map/List），QML 直接用 |
| 「什么算合法档案」口径 | 散在 QML 与云端两处 | 单点收归 `ClassAdmin` |

---

## 六、验证证据（实跑）

- **构建**：`python scripts/_build_viewer.py` → **exit 0**（33s）。
- **重编实证**（防 "no work to do" 假阳性）：
  `build/CMakeFiles/viewer-qt.dir/src/class/class_admin.cpp.obj` 与 `class_admin_import.cpp.obj` 均在 15 分钟内更新。
- **QML 同步**：`build/qml/Stelarith/lab/{ComponentCheck,LayoutLab,MaterialLab}.qml` 到位。
- **门禁**：`node Stelarith-shared-qml/scripts/test-qml-no-network.mjs`
  → **扫描 232 文件 / 0 命中 / 已知债务 0 / 新增违例 0 / PASS**。
- **残留清理**：`copy_directory` 是复制语义、不删旧件，产物里三个旧位文件已手工 `rm`（`build/` 为可弃产物）。

---

## 七、未验证（如实记账，不含糊）

- **未跑真机 GUI 运行时**：无人手点击「导入课表」的实测。`profile` 变成 `QVariantMap` 后，嵌套 `days / lessons / layouts` 在真实 QML 引擎里的取值路径**未经运行时验证** —— 按项目铁律「QML 静态检查全不可信」，此项仍是**未验证**。
- **未跑 viewer 探针**（`_build_class_admin_probe.py` 等未执行）：需云端/真机上下文，本轮未具备。
- **未提交**：改动仍在工作区，未 `git add`/`commit`（提交路径限定，等你点单）。
- **他人未提交改动未触碰**：`scripts/_class_probe.cpp`、`src/class/class_event_model.{h,cpp}` 为在途修改，本轮一个字节都没动。

---

## 八、自抓记账：记忆与磁盘不符

项目 `MEMORY.md` 称「现有 `vnc_client.cpp` 是**安全桩**」——
**磁盘实测：540 行真实 libvncclient 封装**（含 `QTcpServer`/`QTcpSocket`，连本进程回环端口，字节经 Qt socket 与主 WS 的 `vnc-data` 帧互搬）。
「安全」指的是**只连回环、不直连 5900、不碰公网**的设计，不是空桩。
→ 再次印证铁律：**判断某能力是否存在，必须 grep 磁盘/源码，不信记忆与提交信息。**

---

## 九、任务 C 结论（准备，未写码）

用户点单「停止所有前端页面开发，准备切入 H264 底层推流测试」—— 见当日工作日志 §任务C。本批次**未写 H264 代码**。
