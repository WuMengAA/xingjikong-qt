' 体检：把"为什么起不来"打出来，别让用户对着黑框猜。
Option Explicit
Dim sh, fso, here, py, script, cmd
Set sh = CreateObject("WScript.Shell")
Set fso = CreateObject("Scripting.FileSystemObject")
here = fso.GetParentFolderName(WScript.ScriptFullName)
here = fso.GetParentFolderName(here)
py = fso.BuildPath(here, "runtime\python\python.exe")
If Not fso.FileExists(py) Then py = "python"
script = fso.BuildPath(here, "supercloud.py")
cmd = "cmd /c """ & """" & py & """ """ & script & """ doctor & echo. & pause"""
sh.CurrentDirectory = here
sh.Run cmd, 1, False

