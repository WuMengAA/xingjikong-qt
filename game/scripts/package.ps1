# 组装 .xjk 规范目录（<out>/game/{manifest.json,README.md,bin/,assets/,data/}）并调用被控端 pack-plugin-xjk.ps1 校验 + 打包
param(
    [switch]$SkipBuild,
    [string]$OutDir = ''
)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$build = Join-Path $root 'build'
$control = Join-Path (Split-Path -Parent $root) 'Stelarith-control-qt'
$packer = Join-Path $control 'scripts\pack-plugin-xjk.ps1'

if (-not $SkipBuild) {
    & (Join-Path $PSScriptRoot 'build.ps1')
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
}
if (-not (Test-Path (Join-Path $build 'EndfieldRhythm.exe'))) {
    Write-Error "缺少构建产物：$build\EndfieldRhythm.exe（先去 -SkipBuild 跑一次构建）"; exit 1
}
if (-not (Test-Path $packer)) { Write-Error "找不到被控端打包脚本：$packer"; exit 1 }
if (-not $OutDir) { $OutDir = Join-Path $root 'dist' }
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$OutDir = (Resolve-Path $OutDir).Path

$mf = Get-Content (Join-Path $root 'manifest.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$stage = Join-Path $OutDir "$($mf.id)"
if (Test-Path $stage) { Remove-Item -Recurse -Force $stage }
foreach ($sub in 'bin', 'assets', 'data') { New-Item -ItemType Directory -Force -Path (Join-Path $stage $sub) | Out-Null }

Copy-Item -LiteralPath (Join-Path $root 'manifest.json') -Destination $stage
Copy-Item -LiteralPath (Join-Path $root 'README.md') -Destination $stage
Copy-Item -Path (Join-Path $root 'assets\*') -Destination (Join-Path $stage 'assets') -Recurse -Force
Copy-Item -Path (Join-Path $root 'data\*') -Destination (Join-Path $stage 'data') -Recurse -Force

# bin/：主程序 + 根级 DLL（Qt / Ela / ffmpeg）+ windeployqt 生成的插件目录
Get-ChildItem -LiteralPath $build -File | Where-Object { $_.Extension -in '.exe', '.dll' } |
    ForEach-Object { Copy-Item -LiteralPath $_.FullName -Destination (Join-Path $stage 'bin') -Force }
foreach ($dir in 'generic', 'iconengines', 'imageformats', 'multimedia', 'networkinformation', 'platforms', 'styles', 'tls') {
    $src = Join-Path $build $dir
    if (Test-Path -LiteralPath $src) { Copy-Item -LiteralPath $src -Destination (Join-Path $stage 'bin') -Recurse -Force }
}
# 开发目录里的 MANIFEST/README 不会随 windeployqt 变动；bin 中确保没有误拷的散件
Get-ChildItem -LiteralPath (Join-Path $stage 'bin') -File | Where-Object { $_.Extension -notin '.exe', '.dll' } | Remove-Item -Force

& pwsh -NoProfile -File $packer -Src $stage -OutDir $OutDir
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
Write-Host "打包完成：$(Join-Path $OutDir "$($mf.id)-$($mf.version).xjk")（stage 目录：$stage）"