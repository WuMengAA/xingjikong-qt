#!/usr/bin/env node
// 课表禁止手动输入门禁（2026-11-29 · 用户明令）
//
// 背景：课表格子曾提供「双击 → TextInput 手动输入课程名」，与用户
// 「课表不许手动输入、只能从课程池/档案来」的禁令冲突。此处守死两个文件：
// 一旦有人把 TextInput / applySubjectText / 编辑态加回课表格子，直接红。
//
// 用法：node scripts/check-timetable-no-manual-input.mjs
import { readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const root = join(dirname(fileURLToPath(import.meta.url)), "..");
const files = {
  cell: join(root, "Stelarith-control-qt/qml/shell/pages/TimetableEditCell.qml"),
  sheet: join(root, "Stelarith-control-qt/qml/shell/pages/TimetableSheetCard.qml"),
  profile: join(root, "Stelarith-control-qt/qml/shell/pages/TimetableProfileBar.qml"),
};

const forbidden = [
  { file: "cell", needle: "TextInput", why: "格子里出现文本输入框" },
  { file: "cell", needle: "editRequested", why: "格子重新暴露编辑请求" },
  { file: "cell", needle: "signal committed", why: "格子重新暴露文本提交" },
  { file: "sheet", needle: "applySubjectText", why: "表格把自由文本写进课表" },
  { file: "sheet", needle: "editRow", why: "表格重新引入编辑态" },
  { file: "sheet", needle: "editDay", why: "表格重新引入编辑态" },
  { file: "sheet", needle: "双击可手动输入", why: "界面重新提示手动输入课程名" },
  { file: "profile", needle: "ArcInput", why: "档案条重新出现手动输入框" },
  { file: "profile", needle: "createClassGroup", why: "档案条重新允许手输班级名" },
];

let failed = 0;
for (const [key, path] of Object.entries(files)) {
  const text = readFileSync(path, "utf8");
  for (const rule of forbidden.filter((r) => r.file === key)) {
    if (text.includes(rule.needle)) {
      console.error(`FAIL ${path}: 命中「${rule.needle}」—— ${rule.why}`);
      failed += 1;
    }
  }
}

if (failed > 0) {
  console.error(`\n${failed} 项违规：课表只能从课程池点选/拖入，不允许手动输入课程名。`);
  process.exit(1);
}
console.log("PASS 课表无手动输入：格子无 TextInput/applySubjectText/编辑态，档案条无手输班级名");
