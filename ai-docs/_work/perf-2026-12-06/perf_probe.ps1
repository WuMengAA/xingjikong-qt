param(
  [string]$Label = "run",
  [string]$FramePush = "1",       # 1 = default WS preview push on, 0 = STE_ENABLE_WS_FRAME_PUSH=0
  [int]$Seconds = 45,
  [int]$ApiPort = 18094
)
$ErrorActionPreference = "Stop"
$root = $PSScriptRoot
$iso  = Join-Path $root ("iso_" + $Label)
$out  = Join-Path $root ("out_" + $Label)
New-Item -ItemType Directory -Force -Path "$iso\xingjikong" | Out-Null
New-Item -ItemType Directory -Force -Path $out | Out-Null

# 1) WS stub server
$stub = Start-Process -FilePath "pwsh" -ArgumentList @("-NoProfile","-ExecutionPolicy","Bypass","-File", (Join-Path $root "ws_stub.ps1")) -PassThru -WindowStyle Hidden
Start-Sleep -Seconds 2

# 2) agent instance (isolated)
$env:STE_ALLOW_MULTI="1"; $env:STE_ENV="dev"; $env:STE_QT_ALLOW_TEST="1"
$env:STE_QT_UID="test_n7_20091211"; $env:STE_QT_PROVISIONED="1"; $env:STE_QT_CAMPUS_ID="xianlin"
$env:STE_QT_WS_URL="ws://127.0.0.1:18999/ws/agent"; $env:STE_QT_WS_TOKEN="perf-local-only"; $env:STE_QT_CHANNEL="dev"
$env:STE_LOCALAPI_PORT="$ApiPort"; $env:LOCALAPPDATA=$iso
$env:QSG_INFO="1"; $env:QSG_RENDER_TIMING="1"; $env:QT_LOGGING_RULES="qt.scenegraph.time.*=true"
if ($FramePush -eq "0") { $env:STE_ENABLE_WS_FRAME_PUSH="0" } else { Remove-Item Env:STE_ENABLE_WS_FRAME_PUSH -ErrorAction SilentlyContinue }
$p = Start-Process -FilePath "D:\Stelarith\Stelarith-xingjikong-qt\Stelarith-control-qt\build\stelarith-agent-qt.exe" `
  -WorkingDirectory "D:\Stelarith\Stelarith-xingjikong-qt\Stelarith-control-qt\build" `
  -RedirectStandardOutput (Join-Path $out "out.txt") -RedirectStandardError (Join-Path $out "err.txt") -PassThru
Start-Sleep -Seconds 15   # 等启动 + 首帧 + 预热

# token：隔离目录若没有就退回真实目录（loadOrCreateToken 会复用已存在的 64hex）
$tokPath = Join-Path $iso "xingjikong\localapi.token"
$tok = if (Test-Path $tokPath) { (Get-Content $tokPath -Raw).Trim() } else { "" }
if ($tok.Length -ne 64) {
    $realTok = Join-Path $env:TEMP "..\.."  # placeholder
    $realTok = "C:\Users\Administrator\AppData\Local\xingjikong\localapi.token"
    if (Test-Path $realTok) { $tok = (Get-Content $realTok -Raw).Trim() }
}

$h = New-Object System.Net.Http.HttpClient
$h.Timeout = [TimeSpan]::FromSeconds(5)
if ($tok.Length -eq 64) { $h.DefaultRequestHeaders.Add("X-Local-Api-Token", $tok) }

$p.Refresh(); $cpu0 = $p.TotalProcessorTime.TotalSeconds
$t0 = Get-Date
$samples = New-Object System.Collections.ArrayList
while (((Get-Date) - $t0).TotalSeconds -lt $Seconds) {
    $sw = [Diagnostics.Stopwatch]::StartNew()
    try { $r = $h.GetAsync("http://127.0.0.1:$ApiPort/v1/status").GetAwaiter().GetResult(); $code = $r.StatusCode.value__ } catch { $code = -1 }
    $sw.Stop()
    [void]$samples.Add([pscustomobject]@{ ms = $sw.Elapsed.TotalMilliseconds; code = $code })
    Start-Sleep -Milliseconds 20
}
$p.Refresh(); $cpu1 = $p.TotalProcessorTime.TotalSeconds

$ok = $samples | Where-Object { $_.code -eq 200 } | Select-Object -Skip 3
$use = if ($ok.Count -gt 10) { $ok } else { $samples | Select-Object -Skip 3 }
$sorted = $use | Sort-Object ms
$n = $sorted.Count
$res = [ordered]@{
    label = $Label; api_port = $ApiPort; push = $FramePush
    token_len = $tok.Length
    http_200 = ($samples | Where-Object { $_.code -eq 200 }).Count
    http_401 = ($samples | Where-Object { $_.code -eq 401 }).Count
    http_429 = ($samples | Where-Object { $_.code -eq 429 }).Count
    n = $n
    p50 = [math]::Round($sorted[[int]($n*0.5)].ms,1)
    p90 = [math]::Round($sorted[[int]($n*0.9)].ms,1)
    p99 = [math]::Round($sorted[[int]($n*0.99)].ms,1)
    max = [math]::Round($sorted[$n-1].ms,1)
    over16 = ($use | Where-Object { $_.ms -gt 16 }).Count
    over33 = ($use | Where-Object { $_.ms -gt 33 }).Count
    over100 = ($use | Where-Object { $_.ms -gt 100 }).Count
    cpu_sec = [math]::Round($cpu1 - $cpu0, 2)
    window_s = $Seconds
}
$res.GetEnumerator() | ForEach-Object { "$($_.Key)=$($_.Value)" }
"--- top 8 slow ---"
$use | Sort-Object ms -Descending | Select-Object -First 8 | ForEach-Object { "  $([math]::Round($_.ms,1))ms code=$($_.code)" }
"--- frames ---"
"frames=" + ((Get-Content (Join-Path $out "out.txt") | Select-String "time in renderer").Count)
$samples | ConvertTo-Json -Depth 3 | Set-Content (Join-Path $out "latency.json")

if (-not $p.HasExited) { Stop-Process -Id $p.Id -Force }
Stop-Process -Id $stub.Id -Force -ErrorAction SilentlyContinue
"done $Label"
