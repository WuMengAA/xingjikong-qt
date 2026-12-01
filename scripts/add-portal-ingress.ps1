param(
    # Cloudflare API Token，需权限：Account > Cloudflare Tunnel > Edit，Zone > DNS > Edit
    [string]$ApiToken = $env:CF_API_TOKEN,
    [string]$AccountId = "ed7cc9ac1be3bea41051bb4e56ef1279",
    [string]$TunnelId  = "9d95ef14-54c4-4637-894b-0aa91ead6bf6",
    [string]$Zone      = "245959623.xyz",

    # 门户（Vue 账号门户 Stelarith-portal）对外域名与 origin 端口
    [string]$HostName  = "xingjikong",
    [int]   $Port      = 8101,

    [switch]$SkipDns,
    [switch]$WhatIfOnly
)

# ASCII only on purpose (cmd/console friendly).
#
# 作用：给既有 cloudflared 隧道追加 <HostName>.<Zone> -> http://localhost:<Port>，
#       并确保该 hostname 的 DNS CNAME 指回这条隧道。既有规则一概保留，幂等。
#
# 为什么单独写一条（而不是复用 add-cloud-ingress.ps1）：那个脚本把 origin 硬编码成
# 8788（云端 WS），门户是另一个进程、另一个端口，混用会把 control 打错端口。
#
# 用法：
#   $env:CF_API_TOKEN = "cfat_..."
#   .\scripts\add-portal-ingress.ps1 -WhatIfOnly    # 先看会改成什么
#   .\scripts\add-portal-ingress.ps1                # 真改

$ErrorActionPreference = "Stop"
$API = "https://api.cloudflare.com/client/v4"
$HDR = @{ Authorization = "Bearer $ApiToken"; "Content-Type" = "application/json" }

function Info($m) { Write-Host "[*] $m" -ForegroundColor Cyan }
function Ok($m)   { Write-Host "[OK] $m" -ForegroundColor Green }
function Warn($m) { Write-Host "[!] $m" -ForegroundColor Yellow }
function Die($m)  { Write-Host "[X] $m" -ForegroundColor Red; exit 1 }

function Invoke-CF {
    param([string]$Method, [string]$Path, $Body)
    $uri = "$API$Path"
    try {
        if ($null -ne $Body) {
            $json = $Body | ConvertTo-Json -Depth 30 -Compress
            return Invoke-RestMethod -Method $Method -Uri $uri -Headers $HDR -Body $json
        }
        return Invoke-RestMethod -Method $Method -Uri $uri -Headers $HDR
    } catch {
        $detail = $null
        try {
            $resp = $_.Exception.Response
            if ($resp) {
                $reader = New-Object System.IO.StreamReader($resp.GetResponseStream())
                $detail = $reader.ReadToEnd(); $reader.Close()
            }
        } catch { }
        if (-not $detail) { $detail = $_.Exception.Message }
        Die "API $Method $Path failed: $detail"
    }
}

if (-not $ApiToken) { Die "Need -ApiToken or `$env:CF_API_TOKEN (Account: Tunnel Edit + Zone: DNS Edit)." }

$fqdn = "$HostName.$Zone"
$origin = "http://localhost:$Port"

# 1. 读隧道配置
Info "Reading tunnel config ($TunnelId) ..."
$cfg = Invoke-CF GET "/accounts/$AccountId/cfd_tunnel/$TunnelId/configurations"
$ingress = @($cfg.result.config.ingress)
if ($ingress.Count -eq 0) { Die "Tunnel has no ingress rules; refusing to build one from scratch." }

Info "Current ingress ($($ingress.Count) rules):"
$ingress | ForEach-Object {
    $h = if ($_.hostname) { $_.hostname } else { "(catch-all)" }
    Write-Host ("    {0,-34} -> {1}" -f $h, $_.service)
}

# 2. 幂等：同 hostname 已存在则只改 service
$existing = $ingress | Where-Object { $_.hostname -eq $fqdn }
$newRule = [pscustomobject]@{ hostname = $fqdn; service = $origin }

if ($existing) {
    if ($existing.service -eq $origin) {
        Ok "$fqdn already points to $origin; nothing to change."
        $changed = $false
    } else {
        Warn "$fqdn exists with $($existing.service) -> will repoint to $origin"
        $existing.service = $origin
        $changed = $true
    }
} else {
    # 插在最后一条 catch-all（无 hostname 的那条）之前；没有 catch-all 就追加到末尾
    $catchAllIdx = -1
    for ($i = 0; $i -lt $ingress.Count; $i++) {
        if (-not $ingress[$i].hostname) { $catchAllIdx = $i }
    }
    if ($catchAllIdx -ge 0) {
        $ingress = @($ingress[0..($catchAllIdx - 1)]) + $newRule + @($ingress[$catchAllIdx..($ingress.Count - 1)])
    } else {
        $ingress = @($ingress) + $newRule
    }
    Ok "Added $fqdn -> $origin (before catch-all)"
    $changed = $true
}

if ($changed) {
    Info "New ingress order:"
    $ingress | ForEach-Object {
        $h = if ($_.hostname) { $_.hostname } else { "(catch-all)" }
        Write-Host ("    {0,-34} -> {1}" -f $h, $_.service)
    }
    if ($WhatIfOnly) {
        Warn "-WhatIfOnly: not writing tunnel config."
    } else {
        Invoke-CF PUT "/accounts/$AccountId/cfd_tunnel/$TunnelId/configurations" @{ config = @{ ingress = $ingress } } | Out-Null
        Ok "Tunnel config updated."
    }
}

# 3. DNS：CNAME <HostName> -> <TunnelId>.cfargotunnel.com（proxied）
if (-not $SkipDns) {
    Info "Checking DNS for $fqdn ..."
    $zones = Invoke-CF GET "/zones?name=$Zone"
    $zoneId = $zones.result[0].id
    if (-not $zoneId) { Die "Zone $Zone not found for this token." }

    $target = "$TunnelId.cfargotunnel.com"
    $recs = Invoke-CF GET "/zones/$zoneId/dns_records?name=$fqdn"
    $rec = $recs.result | Select-Object -First 1

    if (-not $rec) {
        if ($WhatIfOnly) { Warn "-WhatIfOnly: would create CNAME $fqdn -> $target (proxied)." }
        else {
            Invoke-CF POST "/zones/$zoneId/dns_records" @{
                type = "CNAME"; name = $HostName; content = $target; proxied = $true; ttl = 1
            } | Out-Null
            Ok "Created CNAME $fqdn -> $target"
        }
    } elseif ($rec.type -eq "CNAME" -and $rec.content -eq $target) {
        Ok "DNS already points at this tunnel."
    } else {
        Warn "DNS is $($rec.type) $($rec.content) -> repointing to $target (proxied)"
        if ($WhatIfOnly) { Warn "-WhatIfOnly: would update DNS record $($rec.id)." }
        else {
            Invoke-CF PATCH "/zones/$zoneId/dns_records/$($rec.id)" @{
                type = "CNAME"; name = $HostName; content = $target; proxied = $true; ttl = 1
            } | Out-Null
            Ok "DNS record updated."
        }
    }
}

Ok "Done. Verify: curl -I https://$fqdn/  (expect 302 to /app/#/home)"
