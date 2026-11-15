' 星集控 · 超级云端控制台启动器
'
' 为什么用 .vbs 而不是 .bat：
'   .bat 会让 Windows 分配一个控制台窗口，在老师屏幕上留一个黑框。
'   wscript.exe 是 GUI 子系统宿主，不分配控制台，配合窗口样式 0 完全无感。
'   （这是本仓库踩过的坑，见 Stelarith-cloud/run-cloud-hidden.vbs 的注释。）
'
' 为什么 bWaitOnReturn = True：
'   如果 wscript 立刻退出，用户就看不到任何错误。让它等着，
'   进程活着窗口就在，进程死了窗口就关 —— 至少"没反应"能变成一个可见的事实。
Option Explicit
Dim sh, fso, here, py, script, url, cmd
Set sh = CreateObject("WScript.Shell")
Set fso = CreateObject("Scripting.FileSystemObject")
here = fso.GetParentFolderName(WScript.ScriptFullName)
here = fso.GetParentFolderName(here)          ' launcher/ 的上一级 = 包根

py = fso.BuildPath(here, "runtime\python\pythonw.exe")
If Not fso.FileExists(py) Then
    py = fso.BuildPath(here, "runtime\python\python.exe")
End If
If Not fso.FileExists(py) Then
    py = "python"                              ' 没有随包运行时就用系统的
End If

script = fso.BuildPath(here, "supercloud.py")
If Not fso.FileExists(script) Then
    MsgBox "包不完整：缺 supercloud.py" & vbCrLf & here, 16, "星集控 · 超级云端"
    WScript.Quit 2
End If

cmd = """" & py & """ """ & script & """ serve --open"
sh.CurrentDirectory = here
sh.Run cmd, 0, True

