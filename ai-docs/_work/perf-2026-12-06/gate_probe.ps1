# 无人观看闸门验证（2026-12-06）：桩在握手后 8 s 下发 frame_push{enabled:false}，
# 观察被控端是否真的停抓、日志里能否看到跳过原因。
$ErrorActionPreference = "Stop"
$root = $PSScriptRoot
$iso  = Join-Path $root "iso_gate"
$out  = Join-Path $root "out_gate"
New-Item -ItemType Directory -Force -Path "$iso\xingjikong" | Out-Null
New-Item -ItemType Directory -Force -Path $out | Out-Null
Remove-Item -LiteralPath (Join-Path $iso "xingjikong\agent.env") -ErrorAction SilentlyContinue

# ── WS 桩（握手 + 8 s 后发一条 instruction；不使用 ws_stub.ps1 的哑桩）──
$stubCode = @'
$listener = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, 18999)
$listener.Start()
$client = $listener.AcceptTcpClient()
$stream = $client.GetStream()
$buf = New-Object byte[] 4096
$sb = New-Object System.Text.StringBuilder
do { $n = $stream.Read($buf, 0, $buf.Length); if ($n -le 0) { break } } while (-not ([System.Text.Encoding]::ASCII.GetString($buf, 0, $n) -match "`r`n`r`n"))
$req = [System.Text.Encoding]::ASCII.GetString($buf, 0, $n)
$key = ""
foreach ($line in ($req -split "`r`n")) { if ($line -match '^Sec-WebSocket-Key:\s*(.+)$') { $key = $Matches[1].Trim() } }
$sha1 = [System.Security.Cryptography.SHA1]::Create()
$accept = [Convert]::ToBase64String($sha1.ComputeHash([System.Text.Encoding]::ASCII.GetBytes($key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11")))
$resp = "HTTP/1.1 101 Switching Protocols`r`nUpgrade: websocket`r`nConnection: Upgrade`r`nSec-WebSocket-Accept: $accept`r`n`r`n"
$rb = [System.Text.Encoding]::ASCII.GetBytes($resp)
$stream.Write($rb, 0, $rb.Length); $stream.Flush()
Start-Sleep -Seconds 8
$json = '{"v":1,"type":"instruction","id":"fp-stop-1","payload":{"action":"frame_push","params":{"enabled":false}}}'
$bytes = [System.Text.Encoding]::UTF8.GetBytes($json)
$hdr = [byte[]](0x81, 0x00)
if ($bytes.Length -lt 126) { $hdr[1] = [byte]$bytes.Length }
else { $hdr = [byte[]](0x81, 0x7E, [byte](($bytes.Length -shr 8) -band 0xFF), [byte]($bytes.Length -band 0xFF)) }
$stream.Write($hdr, 0, $hdr.Length)
$stream.Write($bytes, 0, $bytes.Length); $stream.Flush()
Start-Sleep -Seconds 40
$client.Close(); $listener.Stop()
'@
$stubFile = Join-Path $root "ws_stub_gate.ps1"
Set-Content -LiteralPath $stubFile -Value $stubCode -Encoding utf8
$stub = Start-Process -FilePath "pwsh" -ArgumentList @("-NoProfile","-ExecutionPolicy","Bypass","-File", $stubFile) -PassThru -WindowStyle Hidden
Start-Sleep -Seconds 2

$env:STE_ALLOW_MULTI="1"; $env:STE_ENV="dev"; $env:STE_QT_ALLOW_TEST="1"
$env:STE_QT_UID="test_n7_20091211"; $env:STE_QT_PROVISIONED="1"; $env:STE_QT_CAMPUS_ID="xianlin"
$env:STE_QT_WS_URL="ws://127.0.0.1:18999/ws/agent"; $env:STE_QT_WS_TOKEN="perf-local-only"; $env:STE_QT_CHANNEL="dev"
$env:STE_LOCALAPI_PORT="18115"; $env:LOCALAPPDATA=$iso
$env:STE_PREVIEW_INTERVAL_MS="1000"; $env:STE_PREVIEW_MAX_EDGE="854"; $env:STE_PREVIEW_KBPS="400"
Remove-Item Env:STE_ENABLE_WS_FRAME_PUSH -ErrorAction SilentlyContinue

$p = Start-Process -FilePath "D:\Stelarith\Stelarith-xingjikong-qt\Stelarith-control-qt\build\stelarith-agent-qt.exe" `
  -WorkingDirectory "D:\Stelarith\Stelarith-xingjikong-qt\Stelarith-control-qt\build" `
  -RedirectStandardOutput (Join-Path $out "out.txt") -RedirectStandardError (Join-Path $out "err.txt") -PassThru
Start-Sleep -Seconds 40

$log = Join-Path $iso "xingjikong\agent-qt.log"
"--- 闸门与跳过 ---"
Get-Content $log | Select-String -Pattern '画面帧闸门|跳过抓帧|帧#' | Select-Object -Last 18
"frames_total=" + ((Get-Content $log | Select-String -Pattern '帧#').Count)

if (-not $p.HasExited) { Stop-Process -Id $p.Id -Force }
Stop-Process -Id $stub.Id -Force -ErrorAction SilentlyContinue
"done gate"
