<#
  hosts 层网站拦截（防抖音等）。只动自己那段标记区块，绝不碰 hosts 里其它行。

  用法（管理员 PowerShell）：
    .\web-block.ps1 -Status
    .\web-block.ps1 -Enable
    .\web-block.ps1 -Enable -Profile strict
    .\web-block.ps1 -Enable -Extra "www.kuaishou.com","v.kuaishou.com"
    .\web-block.ps1 -Disable

  三个必须知道的洞（不堵等于白配）：
    ① 浏览器 Secure DNS（DoH）：Chrome/Edge 开了它就不走系统 hosts。
       教室机上应关掉：设置 → 隐私 → 安全 → 使用安全 DNS = 关。
       或用组策略 DnsOverHttpsMode=off 统一关。
    ② hosts 不支持通配符：拦 douyin.com 不会顺带拦 v.douyin.com，必须逐条列。
    ③ 只能拦"按域名访问"的程序；硬编码 IP、走代理、装了 VPN 的绕得过去。
       真要彻底拦是防火墙按 IP 段，但抖音 IP 天天变，维护成本高——hosts 是性价比最高的那一层。
#>
[CmdletBinding()]
param(
    [switch]$Enable,
    [switch]$Disable,
    [switch]$Status,
    [ValidateSet('normal', 'strict')][string]$Profile = 'normal',
    [string[]]$Extra = @(),
    [string]$HostsPath = (Join-Path $env:SystemRoot 'System32\drivers\etc\hosts'),
    [switch]$NoFlush
)

$ErrorActionPreference = 'Stop'
$BEGIN = '# >>> Stelarith web-block BEGIN (managed, do not edit by hand)'
$END   = '# <<< Stelarith web-block END'

# normal：只拦抖音自己的主域 + 明确属于抖音的 API/CDN 子域，不误伤头条/西瓜（它们共用 snssdk.com 其它子域）
$DOUYIN_NORMAL = @(
    'douyin.com'
    'www.douyin.com'
    'v.douyin.com'
    'www.iesdouyin.com'
    'iesdouyin.com'
    'lf-douyin-pc-web.douyinstatic.com'
    'sf3-cdn-tos.douyinstatic.com'
    'p3-pc-sign.douyinpic.com'
    'p9-pc-sign.douyinpic.com'
    'v3-web.douyinvod.com'
    'v26-web.douyinvod.com'
    'aweme.snssdk.com'
    'api.amemv.com'
    'api-normal-c-lf.amemv.com'
    'api3-normal-c-lf.amemv.com'
    'api5-normal-c-lf.amemv.com'
)
# strict：连字节系共用 CDN 一起拦，更狠但可能影响其它字节产品
$DOUYIN_STRICT_EXTRA = @(
    'douyinstatic.com'
    'douyinpic.com'
    'douyinvod.com'
    'amemv.com'
    'log.snssdk.com'
    'mon.snssdk.com'
    'dig.snssdk.com'
    'is.snssdk.com'
)

function Get-HostsLines {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { throw "找不到 hosts：$Path" }
    return @(Get-Content -LiteralPath $Path)
}

function Remove-Block {
    param([string[]]$Lines)
    $out = New-Object System.Collections.Generic.List[string]
    $inBlock = $false
    foreach ($l in $Lines) {
        if ($l.Trim() -eq $BEGIN) { $inBlock = $true; continue }
        if ($l.Trim() -eq $END) { $inBlock = $false; continue }
        if (-not $inBlock) { $out.Add($l) }
    }
    return $out
}

function Show-Status {
    param([string[]]$Lines)
    $inBlock = $false
    $hits = @()
    foreach ($l in $Lines) {
        if ($l.Trim() -eq $BEGIN) { $inBlock = $true; continue }
        if ($l.Trim() -eq $END) { $inBlock = $false; continue }
        if ($inBlock -and $l.Trim() -ne '' -and -not $l.Trim().StartsWith('#')) { $hits += $l.Trim() }
    }
    Write-Output "hosts: $HostsPath"
    if ($hits.Count -eq 0) {
        Write-Output '拦截: 未启用（没有 Stelarith 区块）'
    } else {
        Write-Output "拦截: 已启用（$($hits.Count) 条）"
        $hits | ForEach-Object { Write-Output "  $_" }
    }
}

if ($Status) { Show-Status -Lines (Get-HostsLines -Path $HostsPath); exit 0 }

if (-not $Enable -and -not $Disable) {
    Write-Output '没有指定动作。用 -Enable / -Disable / -Status。'
    exit 1
}

$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin -and $HostsPath -eq (Join-Path $env:SystemRoot 'System32\drivers\etc\hosts')) {
    throw '需要管理员权限改 hosts —— 右键 PowerShell「以管理员身份运行」。'
}

$lines = Get-HostsLines -Path $HostsPath
$clean = Remove-Block -Lines $lines

if ($Disable) {
    if ($clean.Count -eq $lines.Count) {
        Write-Output '本来就没有区块，未改动。'
        exit 0
    }
    $backup = "$HostsPath.bak-" + (Get-Date -Format 'yyyyMMdd-HHmmss')
    Copy-Item -LiteralPath $HostsPath -Destination $backup -Force
    Set-Content -LiteralPath $HostsPath -Value $clean -Encoding ASCII
    Write-Output "已移除拦截区块（备份 $backup）"
}
else {
    $domains = @($DOUYIN_NORMAL)
    if ($Profile -eq 'strict') { $domains += $DOUYIN_STRICT_EXTRA }
    $domains += $Extra
    $domains = $domains | ForEach-Object { $_.Trim().ToLower() } |
               Where-Object { $_ -ne '' } | Sort-Object -Unique

    $backup = "$HostsPath.bak-" + (Get-Date -Format 'yyyyMMdd-HHmmss')
    Copy-Item -LiteralPath $HostsPath -Destination $backup -Force

    $block = New-Object System.Collections.Generic.List[string]
    $block.Add($BEGIN)
    # 用 0.0.0.0 而不是 127.0.0.1：本机若正好有服务监听 443/80，回环会真的连上而不是被拦。
    # 注释一律 ASCII —— hosts 用 ANSI 写入，中文会变成问号。
    $block.Add('# sinkhole: 0.0.0.0 avoids hitting a local listener on 443/80')
    foreach ($d in $domains) { $block.Add("0.0.0.0 $d") }
    $block.Add($END)

    $result = @($clean) + @('') + @($block)
    Set-Content -LiteralPath $HostsPath -Value $result -Encoding ASCII
    Write-Output "已写入 $($domains.Count) 条拦截（profile=$Profile，备份 $backup）"
}

if (-not $NoFlush) {
    try { ipconfig /flushdns | Out-Null; Write-Output 'DNS 缓存已清空' }
    catch { Write-Output "清 DNS 缓存失败（不影响 hosts 生效）：$_" }
}

Show-Status -Lines (Get-HostsLines -Path $HostsPath)
