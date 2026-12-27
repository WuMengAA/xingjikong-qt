# 组装 .xjk v3 广播站插件包（纯资源：manifest.json / xjk.patch.yml / ui / scripts / assets）
# 宿主已内编 broadcast.station 页面与 VoiceHub 客户端；插件包不携带任何可执行文件。
param(
    [string]$OutDir = ''
)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
if (-not $OutDir) { $OutDir = Join-Path $root 'dist' }
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null

$mf = Get-Content (Join-Path $root 'manifest.json') -Raw -Encoding UTF8 | ConvertFrom-Json
if ([int]$mf.xjkVersion -ne 3) { Write-Error "manifest.xjkVersion 必须为 3（当前 $($mf.xjkVersion)）"; exit 1 }
if ([string]$mf.runtime -ne 'host') { Write-Error "manifest.runtime 必须为 host（当前 $($mf.runtime)）"; exit 1 }
if ([string]$mf.id -ne 'broadcast') { Write-Error "manifest.id 必须为 broadcast（当前 $($mf.id)）"; exit 1 }
if (-not ($mf.capabilities -contains 'broadcast.station')) { Write-Error 'manifest.capabilities 必须包含 broadcast.station'; exit 1 }
if (-not $mf.entry.ui -and -not $mf.entry.script) { Write-Error 'manifest.entry 需声明 ui 或 script'; exit 1 }
foreach ($rel in @($mf.entry.ui, $mf.entry.script)) {
    if (-not $rel) { continue }
    if (-not (Test-Path -LiteralPath (Join-Path $root ($rel -replace '/', '\')))) { Write-Error "入口缺失：$rel"; exit 1 }
}
if (-not (Test-Path -LiteralPath (Join-Path $root 'xjk.patch.yml'))) { Write-Error '缺少 xjk.patch.yml'; exit 1 }

$stage = Join-Path $OutDir "$($mf.id)"
if (Test-Path -LiteralPath $stage) { Remove-Item -Recurse -Force -LiteralPath $stage }
New-Item -ItemType Directory -Force -Path $stage | Out-Null
Copy-Item -LiteralPath (Join-Path $root 'manifest.json') -Destination $stage
Copy-Item -LiteralPath (Join-Path $root 'xjk.patch.yml') -Destination $stage
if (Test-Path -LiteralPath (Join-Path $root 'README.md')) {
    Copy-Item -LiteralPath (Join-Path $root 'README.md') -Destination $stage
}
foreach ($sub in 'ui', 'assets', 'data') {
    $src = Join-Path $root $sub
    if (Test-Path -LiteralPath $src) {
        Copy-Item -LiteralPath $src -Destination (Join-Path $stage $sub) -Recurse -Force
    }
}
New-Item -ItemType Directory -Force -Path (Join-Path $stage 'scripts') | Out-Null
$scriptsRoot = Join-Path $root 'scripts'
Get-ChildItem -LiteralPath $scriptsRoot -Recurse -File -Filter '*.js' | ForEach-Object {
    $rel = $_.FullName.Substring($scriptsRoot.Length).TrimStart('\')
    $dst = Join-Path $stage "scripts\$rel"
    New-Item -ItemType Directory -Force -Path (Split-Path $dst -Parent) | Out-Null
    Copy-Item -LiteralPath $_.FullName -Destination $dst -Force
}

# v3 合规自检：任意目录不得有可执行文件，根目录不得有 bin/。
$forbidden = Get-ChildItem -LiteralPath $stage -Recurse -File | Where-Object {
    $_.Extension -in '.exe', '.dll', '.so', '.dylib', '.pyd', '.msi', '.bat', '.cmd', '.ps1', '.vbs', '.jar', '.com', '.scr'
}
if ($forbidden) { Write-Error "包内出现禁止的可执行文件：$($forbidden[0].FullName)"; exit 1 }
if (Test-Path -LiteralPath (Join-Path $stage 'bin')) { Write-Error 'v3 包禁止 bin/ 目录'; exit 1 }
$links = Get-ChildItem -LiteralPath $stage -Recurse | Where-Object { $_.Attributes -band [System.IO.FileAttributes]::ReparsePoint }
if ($links) { Write-Error "v3 包禁止符号链接：$($links[0].FullName)"; exit 1 }

$out = Join-Path $OutDir "$($mf.id)-$($mf.version).xjk"
if (Test-Path -LiteralPath $out) { Remove-Item -LiteralPath $out -Force }
$tmp = Join-Path $env:TEMP "$($mf.id)-$($mf.version)-$(Get-Random).zip"
Compress-Archive -Path (Join-Path $stage '*') -DestinationPath $tmp -CompressionLevel Optimal -Force
Move-Item -LiteralPath $tmp -Destination $out -Force
$sha = (Get-FileHash -LiteralPath $out -Algorithm SHA256).Hash.ToLower()
$size = (Get-Item -LiteralPath $out).Length
Write-Host "Out=$out"
Write-Host "Sha256=$sha"
Write-Host "Size=$size"