# 安装目录实例一轮（2026-12-06）：从 C:\Program Files\Stelarith 起一个隔离测试实例，
# 看 QML 是否报错、能否单实例起来，并截图留证。
# 注意：当前会话非提升权限，无法覆盖安装目录里的 exe；本脚本跑的是**已安装的二进制**。
$ErrorActionPreference = "Stop"
$root = $PSScriptRoot
$iso  = Join-Path $root "iso_install"
$out  = Join-Path $root "out_install"
$inst = "C:\Program Files\Stelarith"
New-Item -ItemType Directory -Force -Path "$iso\xingjikong" | Out-Null
New-Item -ItemType Directory -Force -Path $out | Out-Null
Remove-Item -LiteralPath (Join-Path $iso "xingjikong\agent.env") -ErrorAction SilentlyContinue

$stub = Start-Process -FilePath "pwsh" -ArgumentList @("-NoProfile","-ExecutionPolicy","Bypass","-File", (Join-Path $root "ws_stub.ps1")) -PassThru -WindowStyle Hidden
Start-Sleep -Seconds 2

$env:STE_ALLOW_MULTI="1"; $env:STE_ENV="dev"; $env:STE_QT_ALLOW_TEST="1"
$env:STE_QT_UID="test_n7_20091211"; $env:STE_QT_PROVISIONED="1"; $env:STE_QT_CAMPUS_ID="xianlin"
$env:STE_QT_WS_URL="ws://127.0.0.1:18999/ws/agent"; $env:STE_QT_WS_TOKEN="perf-local-only"; $env:STE_QT_CHANNEL="dev"
$env:STE_LOCALAPI_PORT="18118"; $env:LOCALAPPDATA=$iso
$env:STE_PREVIEW_INTERVAL_MS="1000"; $env:STE_PREVIEW_MAX_EDGE="854"; $env:STE_PREVIEW_KBPS="400"
Remove-Item Env:STE_ENABLE_WS_FRAME_PUSH -ErrorAction SilentlyContinue

$p = Start-Process -FilePath (Join-Path $inst "stelarith-agent-qt.exe") -WorkingDirectory $inst `
  -RedirectStandardOutput (Join-Path $out "out.txt") -RedirectStandardError (Join-Path $out "err.txt") -PassThru
Start-Sleep -Seconds 22

"--- 进程（同名）---"
Get-Process stelarith-agent-qt -ErrorAction SilentlyContinue | Select-Object Id,StartTime | Format-Table -AutoSize
"our_pid=" + $p.Id + " exited=" + $p.HasExited

"--- stderr 里的 QML 报错 ---"
$err = Get-Content (Join-Path $out "err.txt") -Raw -Encoding utf8
$qmlErrs = ($err -split "`n") | Select-String -Pattern 'Type .* unavailable|is not a type|Cannot read property|Error: ' 
if ($qmlErrs) { $qmlErrs | Select-Object -First 10 } else { "（无）" }

"--- 截图 ---"
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
$b = [System.Windows.Forms.SystemInformation]::VirtualScreen
$bmp = New-Object System.Drawing.Bitmap($b.Width, $b.Height)
$g = [System.Drawing.Graphics]::FromImage($bmp)
$g.CopyFromScreen($b.X, $b.Y, 0, 0, $bmp.Size)
$shot = Join-Path $out "install_shot.png"
$bmp.Save($shot, [System.Drawing.Imaging.ImageFormat]::Png)
$g.Dispose(); $bmp.Dispose()
"shot=" + $shot + " bytes=" + (Get-Item $shot).Length

"--- 日志尾部 ---"
$log = Join-Path $iso "xingjikong\agent-qt.log"
Get-Content $log -Tail 6

if (-not $p.HasExited) { Stop-Process -Id $p.Id -Force }
Stop-Process -Id $stub.Id -Force -ErrorAction SilentlyContinue
"done install"
