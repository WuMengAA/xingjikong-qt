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
