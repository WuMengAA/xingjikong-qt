# 凌晨接续自动化 · 执行记录

> 真源：`待办接续-2026-10-27-凌晨.md`（开工先读「二、待办顺序」与「六、进度」）
> 每次只记高层结论，不搬完整交付。

## 2026-10-27 05:48 轮

- 读到进度指针：F 收尾 + G3/G4/G5/G6 已完成，下一步 = **I（PPT 翻页与 PowerPoint/WPS 插件）**。
- 完成 I1+I2：新增 `ppt_domain.{h,cpp}`（GetActiveObject + IDispatch，永不 CoCreateInstance），
  5 条指令（ppt_status/next/prev/goto/app），viewer 端 4 件面板 QML + 1 面板声明 + 1 动作。
- 闭环全走完：编译 exit 0 → 独立域探针 + 面板专属 QML 探针 8/8 → viewer 冒烟 exit 124 →
  门禁（ui-terms 7/7、file-size PASS、action-manifest 22/1 存量）→ 三仓提交（agent 557d6f2 /
  viewer fb61226 / meta 1f80e0e，两子仓已 push outer）→ agent/viewer 双 --apply 部署，
  pid 10668 / 31808 存活、日志 0 异常 → 回写清单「六、进度」+ 当日 memory + 加减归档。
- 关键未验证：**放映中翻页没实跑**（本机 PowerPoint 无文稿，进不了放映态；需真 pptx + F5）。
- 关键新知识：Qt 自带 `qml.exe` 是 GUI 子系统 ⇒ 探针输出全丢（假通过），须自编控制台 runner；
  UiPanelHost 按需加载 ⇒ 主窗冒烟碰不到新面板，必须单写面板探针。
- 下一轮起点：**H（画图内核 annotate_domain，QQuickPaintedItem + QML Window）**；
  H 完成后回头补 I3（PPT 每页批注）。
