$ErrorActionPreference = "Stop"
$log = Join-Path $PSScriptRoot "ws_stub.log"
function Log($m) { Add-Content -LiteralPath $log -Value ("{0} {1}" -f (Get-Date -Format 'HH:mm:ss.fff'), $m) }

$listener = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, 18999)
$listener.Start()
Log "listen 127.0.0.1:18999"

$deadline = (Get-Date).AddSeconds(180)
while ((Get-Date) -lt $deadline) {
    if (-not $listener.Pending()) { Start-Sleep -Milliseconds 100; continue }
    $client = $listener.AcceptTcpClient()
    $stream = $client.GetStream()
    $stream.ReadTimeout = 5000
    Log "client connected"

    # read HTTP handshake headers
    $buf = New-Object byte[] 4096
    $sb = New-Object System.Text.StringBuilder
    try {
        do {
            $n = $stream.Read($buf, 0, $buf.Length)
            if ($n -le 0) { break }
            [void]$sb.Append([System.Text.Encoding]::ASCII.GetString($buf, 0, $n))
        } while ($sb.ToString() -notmatch "`r`n`r`n")
    } catch { }
    $req = $sb.ToString()
    $key = ""
    foreach ($line in ($req -split "`r`n")) {
        if ($line -match '^Sec-WebSocket-Key:\s*(.+)$') { $key = $Matches[1].Trim() }
    }
    if ($key -eq "") { Log "no ws key, closing"; $client.Close(); continue }
    $sha1 = [System.Security.Cryptography.SHA1]::Create()
    $hash = $sha1.ComputeHash([System.Text.Encoding]::ASCII.GetBytes($key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"))
    $accept = [Convert]::ToBase64String($hash)
    $resp = "HTTP/1.1 101 Switching Protocols`r`nUpgrade: websocket`r`nConnection: Upgrade`r`nSec-WebSocket-Accept: $accept`r`n`r`n"
    $rb = [System.Text.Encoding]::ASCII.GetBytes($resp)
    $stream.Write($rb, 0, $rb.Length); $stream.Flush()
    Log "handshake done, holding connection"

    # hold connection, discard incoming bytes until client closes or deadline
    $stream.ReadTimeout = 2000
    $bytes = 0
    while ((Get-Date) -lt $deadline) {
        try {
            $n = $stream.Read($buf, 0, $buf.Length)
            if ($n -le 0) { break }
            $bytes += $n
        } catch [System.IO.IOException] {
            # read timeout -> keep holding
        } catch { break }
        if (-not $client.Connected) { break }
    }
    Log "client closed (bytes received: $bytes)"
    try { $client.Close() } catch { }
}
$listener.Stop()
Log "stub exit"
