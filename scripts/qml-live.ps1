# QML 改动自动重跑（本地调试用，2026-12-10）
#
# 与 qml-preview.ps1 的关系：
#   qml-preview.ps1 = 手动跑一次，改完要关掉再跑；
#   本脚本 = 盯着文件，改完自动 kill + 重启预览（几百毫秒级反馈）。
#
# 为什么不做"引擎内热重载"（clearComponentCache + 重建根对象）：
#   那是给已装客户端推 QML 补丁用的能力，代价是状态全丢（正在播放/当前页/滚动位置）。
#   本地调试要的只是"改一行看见结果"，重启一个独立预览进程最便宜、最不会骗人
#   —— 预览进程里跑的就是磁盘上那份 QML，没有缓存层可以骗你。
#
# 用法：
#   pwsh scripts/qml-live.ps1 -Qml Stelarith-control-qt/build/qml/shell/pages/settings/_probe_x.qml
#   pwsh scripts/qml-live.ps1 -Qml <文件> -Watch <目录> -DebounceMs 250
#
# 默认监控：该 QML 所在目录 + Stelarith-control-qt/qml + Stelarith-shared-qml + ui/qtshadcn/src/qml
# （改组件、改主题都会触发重跑；只改被 include 的 .qml 才需要，改 C++ 不在这里管）。
param(
    [Parameter(Mandatory = $true)][string]$Qml,
    [string[]]$Watch = @(),
    [string]$QtBin = 'D:\QTqwq\6.12.0\msvc2022_64\bin',
    [int]$DebounceMs = 250
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$build = Join-Path $root 'Stelarith-control-qt\build\qml'

if (-not (Test-Path -LiteralPath $QtBin)) { throw "Qt bin 不存在：$QtBin" }
if (-not (Test-Path -LiteralPath $Qml)) { throw "QML 不存在：$Qml" }

$qmlExe = Join-Path $QtBin 'qml.exe'
$componentsSrc = Join-Path $root 'ui\qtshadcn\src\qml\Components'
$componentsDst = Join-Path $build 'QtShadcn\qml\Components'

# 预览前把插件组件源同步过去（否则看到的是旧件，误判"改了没生效"）
function Sync-Components {
    if ((Test-Path -LiteralPath $componentsSrc) -and (Test-Path -LiteralPath $componentsDst)) {
        Get-ChildItem $componentsSrc -Filter '*.qml' | ForEach-Object {
            Copy-Item $_.FullName (Join-Path $componentsDst $_.Name) -Force
        }
    }
}

$env:PATH = "$QtBin;$(Join-Path $build 'QtShadcn');$env:PATH"
$env:QT_FORCE_STDERR_LOGGING = '1'

$argsList = @(
    '-I', (Join-Path $root 'Stelarith-shared-qml'),
    '-I', (Join-Path $root 'Stelarith-control-qt\qml'),
    '-I', $build,
    $Qml
)

$watchDirs = @()
if ($Watch.Count -gt 0) { $watchDirs = $Watch }
else {
    $watchDirs = @(
        (Split-Path -Parent (Resolve-Path -LiteralPath $Qml).Path),
        (Join-Path $root 'Stelarith-control-qt\qml'),
        (Join-Path $root 'Stelarith-shared-qml'),
        (Join-Path $root 'ui\qtshadcn\src\qml')
    )
}
$watchDirs = $watchDirs | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -Unique

function Tree-Stamp {
    # 目录树里最新的 mtime + 文件数：任何增删改都会变，比逐个 FileSystemWatcher 稳
    # ⚠ 不能用 -Include 配 -LiteralPath：那个组合不生效（筛选被忽略，扫出空集），
    #   表现是"改了文件也不重跑"，第一次实测就踩了。用后置 Where-Object 稳。
    $latest = [datetime]::MinValue
    $count = 0
    foreach ($d in $watchDirs) {
        Get-ChildItem -LiteralPath $d -Recurse -File -ErrorAction SilentlyContinue |
            Where-Object { $_.Extension -eq '.qml' -or $_.Extension -eq '.js' } |
            ForEach-Object {
                $count++
                if ($_.LastWriteTimeUtc -gt $latest) { $latest = $_.LastWriteTimeUtc }
            }
    }
    return "$($latest.Ticks)/$count"
}

function Start-Preview {
    Sync-Components
    Write-Host "[qml-live] 启动预览 $([IO.Path]::GetFileName($Qml))" -ForegroundColor Cyan
    return Start-Process -FilePath $qmlExe -ArgumentList $argsList -PassThru
}

Write-Host "[qml-live] 监控目录：" -ForegroundColor DarkGray
$watchDirs | ForEach-Object { Write-Host "  $_" -ForegroundColor DarkGray }

$proc = Start-Preview
$stamp = Tree-Stamp

while ($true) {
    Start-Sleep -Milliseconds 350
    if ($proc.HasExited) {
        Write-Host "[qml-live] 预览已关闭（退出码 $($proc.ExitCode)），停止监控" -ForegroundColor Yellow
        break
    }
    $now = Tree-Stamp
    if ($now -ne $stamp) {
        $stamp = $now
        Start-Sleep -Milliseconds $DebounceMs
        $stamp = Tree-Stamp
        try { if (-not $proc.HasExited) { $proc.Kill(); $proc.WaitForExit(3000) | Out-Null } } catch {}
        $proc = Start-Preview
    }
}

exit 0
