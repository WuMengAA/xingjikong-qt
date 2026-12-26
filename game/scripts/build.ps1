# 配置（如尚未配置）+ 编译 EndfieldRhythm + windeployqt 部署运行库
param(
    [string]$QtPrefix = 'D:\QTqwq\6.12.0\msvc2022_64',
    [string]$CMake = 'D:\QTqwq\Tools\CMake_64\bin\cmake.exe',
    [string]$Ninja = 'D:\QTqwq\Tools\Ninja\ninja.exe',
    [string]$VcVars = 'C:\Program Files (x86)\Microsoft Visual Studio\18\BuildTools\VC\Auxiliary\Build\vcvars64.bat',
    [switch]$Reconfigure
)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$build = Join-Path $root 'build'

if ($Reconfigure -or -not (Test-Path (Join-Path $build 'build.ninja'))) {
    $ninjaFwd = $Ninja -replace '\\', '/'
    $qtFwd = $QtPrefix -replace '\\', '/'
    $cfg = "call `"$VcVars`" >nul && `"$CMake`" -S `"$root`" -B `"$build`" -G Ninja -DCMAKE_BUILD_TYPE=Release -DCMAKE_MAKE_PROGRAM=`"$ninjaFwd`" -DCMAKE_PREFIX_PATH=`"$qtFwd`""
    cmd /c $cfg
    if ($LASTEXITCODE -ne 0) { Write-Error "CMake 配置失败 ($LASTEXITCODE)"; exit $LASTEXITCODE }
}

$b = "call `"$VcVars`" >nul && `"$CMake`" --build `"$build`" --target EndfieldRhythm"
cmd /c $b
if ($LASTEXITCODE -ne 0) { Write-Error "编译失败 ($LASTEXITCODE)"; exit $LASTEXITCODE }

$deploy = Join-Path $QtPrefix 'bin\windeployqt.exe'
& $deploy --release --no-translations (Join-Path $build 'EndfieldRhythm.exe')
if ($LASTEXITCODE -ne 0) { Write-Error "windeployqt 失败 ($LASTEXITCODE)"; exit $LASTEXITCODE }
Write-Host "构建完成：$(Join-Path $build 'EndfieldRhythm.exe')"