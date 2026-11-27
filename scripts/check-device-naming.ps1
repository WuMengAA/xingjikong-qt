# 设备命名合规检查（只读）
# 规范真源：ai-docs/docs/命名与版本约定.md §9
# 用法：pwsh -File scripts\check-device-naming.ps1 [-Server https://...] [-Token xxx] [-Schools xlzx,abc]

param(
    [string]$Server = 'https://control.245959623.xyz',
    [string]$Token,
    [string[]]$Schools = @('xlzx')
)

$ErrorActionPreference = 'Stop'

if (-not $Token) {
    $envFile = Join-Path $PSScriptRoot '..\Stelarith-cloud\.env'
    if (-not (Test-Path -LiteralPath $envFile)) { throw "未找到 .env：$envFile（或用 -Token 传入）" }
    $line = Select-String -LiteralPath $envFile -Pattern '^\s*CLOUD_VIEWER_TOKEN\s*=' | Select-Object -First 1
    if (-not $line) { throw ".env 里没有 CLOUD_VIEWER_TOKEN" }
    $Token = ($line.Line -replace '^\s*CLOUD_VIEWER_TOKEN\s*=\s*', '').Trim().Trim('"').Trim("'")
}

$classRe = '^class_[a-z][a-z0-9]{1,5}(_[a-z][a-z0-9]{1,5})?_[0-9]{4}_[0-9]{2}(_([fb]|s[0-9]{2}))?$'
$adminRe = '^admin_[a-z][a-z0-9]{1,5}((_[a-z][a-z0-9]{1,5})?_[0-9]{4}_[0-9]{2})?$'
$testRe  = '^test_[a-z0-9][a-z0-9_]{1,23}$'

$devices = Invoke-RestMethod -Uri "$Server/api/devices" -Headers @{ Authorization = "Bearer $Token" } -TimeoutSec 30
if ($devices.devices) { $devices = $devices.devices }

$rows = foreach ($d in $devices) {
    $uid  = [string]$d.uid
    $name = [string]$d.name
    $verdict = 'RENAME'
    $reason  = ''

    if ($uid -match '^(probe_|class_e2e_)') {
        $verdict = 'REMOVE'; $reason = '测试残留'
    }
    elseif ($uid -match $testRe) {
        $verdict = 'PASS'; $reason = '测试机（注意 7 天 TTL）'
    }
    elseif ($uid -match $classRe -or $uid -match $adminRe) {
        $school = if ($uid -match '^(class|admin)_([a-z][a-z0-9]{1,5})') { $Matches[2] } else { '' }
        if ($Schools -contains $school) { $verdict = 'PASS' }
        else { $reason = "校简称未登记：$school" }
    }
    else {
        $reason = '不符 uid 结构'
    }

    if ($verdict -eq 'PASS' -and $name -match '^(DESKTOP-|WIN-|LAPTOP-)') {
        $reason = 'uid 合规但 name 是主机名'
    }
    if ($verdict -eq 'PASS' -and $name -match '^[A-Za-z]?\d*[A-Za-z]?$' -and $name.Length -le 2) {
        $reason = 'uid 合规但 name 无意义'
    }

    [pscustomobject]@{
        uid     = $uid
        name    = $name
        version = [string]$d.version
        online  = if ($d.online) { '在线' } else { '离线' }
        verdict = $verdict
        reason  = $reason
    }
}

$rows | Sort-Object verdict, uid | Format-Table -AutoSize | Out-String -Width 200 | Write-Output

$pass = @($rows | Where-Object verdict -eq 'PASS').Count
$rename = @($rows | Where-Object verdict -eq 'RENAME').Count
$remove = @($rows | Where-Object verdict -eq 'REMOVE').Count
Write-Output "合计 $($rows.Count) 条：合规 $pass / 待改名 $rename / 待清理 $remove"

if ($rename -gt 0 -or $remove -gt 0) { exit 1 }
exit 0


$devices = Invoke-RestMethod -Uri "$Server/api/devices" -Headers @{ Authorization = "Bearer $Token" } -TimeoutSec 30
if ($devices.devices) { $devices = $devices.devices }

$rows = foreach ($d in $devices) {
    $uid  = [string]$d.uid
    $name = [string]$d.name
    $verdict = 'RENAME'
    $reason  = ''

    if ($uid -match '^(probe_|class_e2e_)') {
        $verdict = 'REMOVE'; $reason = '测试残留'
    }
    elseif ($uid -match $testRe) {
        $verdict = 'PASS'; $reason = '测试机（注意 7 天 TTL）'
    }
    elseif ($uid -match $classRe -or $uid -match $adminRe) {
        $school = if ($uid -match '^(class|admin)_([a-z][a-z0-9]{1,5})') { $Matches[2] } else { '' }
        if ($Schools -contains $school) { $verdict = 'PASS' }
        else { $reason = "校简称未登记：$school" }
    }
    else {
        $reason = '不符 uid 结构'
    }

    if ($verdict -eq 'PASS' -and $name -match '^(DESKTOP-|WIN-|LAPTOP-)') {
        $reason = 'uid 合规但 name 是主机名'
    }
    if ($verdict -eq 'PASS' -and $name -match '^[A-Za-z]?\d*[A-Za-z]?$' -and $name.Length -le 2) {
        $reason = 'uid 合规但 name 无意义'
    }

    [pscustomobject]@{
        uid     = $uid
        name    = $name
        version = [string]$d.version
        online  = if ($d.online) { '在线' } else { '离线' }
        verdict = $verdict
        reason  = $reason
    }
}

$rows | Sort-Object verdict, uid | Format-Table -AutoSize | Out-String -Width 200 | Write-Output

$pass = @($rows | Where-Object verdict -eq 'PASS').Count
$rename = @($rows | Where-Object verdict -eq 'RENAME').Count
$remove = @($rows | Where-Object verdict -eq 'REMOVE').Count
Write-Output "合计 $($rows.Count) 条：合规 $pass / 待改名 $rename / 待清理 $remove"

if ($rename -gt 0 -or $remove -gt 0) { exit 1 }
exit 0
