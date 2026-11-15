' 首次初始化：建目录、生成配置与令牌。跑完会弹出结果。
Option Explicit
Dim sh, fso, here, py, script, cmd, rc
Set sh = CreateObject("WScript.Shell")
Set fso = CreateObject("Scripting.FileSystemObject")
here = fso.GetParentFolderName(WScript.ScriptFullName)
here = fso.GetParentFolderName(here)
py = fso.BuildPath(here, "runtime\python\python.exe")
If Not fso.FileExists(py) Then py = "python"
script = fso.BuildPath(here, "supercloud.py")
cmd = """" & py & """ """ & script & """ init"
sh.CurrentDirectory = here
rc = sh.Run(cmd, 1, True)
If rc = 0 Then
    MsgBox "初始化完成。" & vbCrLf & vbCrLf & "接下来双击「启动控制台」。", 64, "星集控 · 超级云端"
Else
    MsgBox "初始化失败（退出码 " & rc & "）。" & vbCrLf & "请打开命令行在包根目录执行：" & vbCrLf & "  python supercloud.py doctor", 16, "星集控 · 超级云端"
End If

