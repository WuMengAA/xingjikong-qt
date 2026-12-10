<#
  修复被安装包冲掉的被控端身份（agent.env）。

  为什么需要它（2026-12-10 八班事故）：
    0.7.1 及更早的 msi-post-install.cmd 每次升级都无条件截断重写 agent.env，
    把 uid 打回 TEST1、令牌清空、地址改成 127.0.0.1。设备从此不连云端，
    界面上只显示一个灰点，没有任何人知道为什么。4804b11 已改成"已存在则跳过"，
    但坏值一旦写进去，新安装包不会主动纠它 —— 就用这个脚本纠。

  用法（管理员 PowerShell，在教室机上跑）：
    .\fix-agent-identity.ps1 -Uid class_xlzx_2028_08
    .\fix-agent-identity.ps1 -Uid class_xlzx_2028_08 -Token <48位令牌>
    .\fix-agent-identity.ps1 -Uid class_xlzx_2028_08 -WhatIfOnly

  只看不改：-WhatIfOnly
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$Uid,
    [string]$Token = '0123456789abcdef0123',
    [string]$Url = 'wss://control.245959623.xyz/ws/agent',
    [string]$AppDir = 'C:\Program Files\Stelarith',
    [switch]$WhatIfOnly,
    [switch]$NoRestart
)

$ErrorActionPreference = 'Stop'
$envFile = Join-Path $AppDir 'agent.env'

function Read-Current {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return $null }
    $map = @{}
    foreach ($line in Get-Content -LiteralPath $Path) {
        $t = $line.Trim()
        if ($t -match '^set\s+"([^"]+)=(.*)"$') { $map[$Matches[1]] = $Matches[2]; continue }
        if ($t -match '^([A-Za-z_][A-Za-z0-9_]*)=(.*)$') { $map[$Matches[1]] = $Matches[2] }
    }
    return $map
}

$cur = Read-Current -Path $envFile
Write-Output "目标文件: $envFile"
if ($null -eq $cur) {
    Write-Output "现状: 文件不存在（首次安装从未执行，或安装脚本没跑起来）"
} else {
    Write-Output ("现状: UID={0}  TOKEN={1}  URL={2}" -f
        $(if ($cur.ContainsKey('STE_QT_UID')) { $cur['STE_QT_UID'] } else { '<缺>' }),
        $(if ($cur['STE_QT_WS_TOKEN']) { "<$($cur['STE_QT_WS_TOKEN'].Length) 字符>" } else { '<空>' }),
        $(if ($cur.ContainsKey('STE_QT_WS_URL')) { $cur['STE_QT_WS_URL'] } else { '<缺>' }))
}

$shotDir = if ($cur -and $cur['STE_QT_SHOT_DIR']) { $cur['STE_QT_SHOT_DIR'] } else { Join-Path $AppDir 'shots' }

$content = @(
    'rem Repaired by fix-agent-identity.ps1. Edit values, then restart the agent.'
    ('set "STE_QT_WS_URL={0}"' -f $Url)
    ('set "STE_QT_WS_TOKEN={0}"' -f $Token)
    ('set "STE_QT_UID={0}"' -f $Uid)
    ('set "STE_QT_SHOT_DIR={0}"' -f $shotDir)
)

if ($WhatIfOnly) {
    Write-Output '--- 将要写入 ---'
    $content | ForEach-Object { Write-Output $_ }
    Write-Output '--- 未写入（-WhatIfOnly）---'
    exit 0
}

$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    throw "需要管理员权限写 $AppDir —— 右键 PowerShell「以管理员身份运行」再来一次。"
}

New-Item -ItemType Directory -Force -Path $AppDir | Out-Null
$tmp = "$envFile.tmp"
Set-Content -LiteralPath $tmp -Value $content -Encoding ASCII
Move-Item -LiteralPath $tmp -Destination $envFile -Force
Write-Output "已写入: $envFile"

if ($NoRestart) { Write-Output '未重启（-NoRestart）。'; exit 0 }

$proc = Get-Process -Name 'stelarith-agent-qt' -ErrorAction SilentlyContinue
if ($proc) {
    $proc | Stop-Process -Force
    Start-Sleep -Milliseconds 900
    Write-Output "已停旧实例: $($proc.Id -join ', ')"
}
$exe = Join-Path $AppDir 'stelarith-agent-qt.exe'
if (-not (Test-Path -LiteralPath $exe)) { throw "找不到 $exe —— 先把安装包装上，再跑本脚本。" }
Start-Process -FilePath $exe -WorkingDirectory $AppDir
Write-Output "已拉起: $exe"
Write-Output '约 10 秒后到 https://control.245959623.xyz/api/devices 看这台设备是否 online。'
