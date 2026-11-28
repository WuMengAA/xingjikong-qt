# 被控端构建包装（2026-11-29 · 修本机 MSVC 构建环境）
#
# 问题：普通 PowerShell 里直接跑 cmake --build 时，Ninja 调用的 cl.exe 没有
# INCLUDE/LIB/PATH，报 C1083「无法打开 type_traits」。vcvars64.bat 和头文件都在，
# 只是当前进程没加载环境。
#
# 用法：
#   pwsh -File scripts/build-control.ps1
#   pwsh -File scripts/build-control.ps1 -Target stelarith-agent-qt -Config Release
#
# 说明：只影响本进程及其子进程，不改系统/用户级 INCLUDE/LIB，避免污染其它工具链。
param(
    [string]$BuildDir = "D:\Stelarith\Stelarith-xingjikong-qt\Stelarith-control-qt\build",
    [string]$Target = "stelarith-agent-qt",
    [string]$Config = "Release",
    [string]$CMake = "D:\QTqwq\Tools\CMake_64\bin\cmake.exe"
)

$ErrorActionPreference = "Stop"
$vcvars = "C:\Program Files (x86)\Microsoft Visual Studio\18\BuildTools\VC\Auxiliary\Build\vcvars64.bat"

if (-not (Test-Path -LiteralPath $vcvars)) { throw "找不到 vcvars64.bat：$vcvars" }
if (-not (Test-Path -LiteralPath $CMake)) { throw "找不到 cmake：$CMake" }
if (-not (Test-Path -LiteralPath (Join-Path $BuildDir "CMakeCache.txt"))) {
    throw "构建目录未配置：$BuildDir（先跑 cmake -S ... -B ...）"
}

# 把 vcvars64 的环境灌进当前 PowerShell 进程；只对本进程及子进程生效。
$envLines = cmd.exe /c "call `"$vcvars`" >nul 2>&1 && set"
foreach ($line in $envLines) {
    if ($line -match '^([^=]+)=(.*)$') {
        Set-Item -Path ("Env:" + $matches[1]) -Value $matches[2]
    }
}

$cl = Get-Command cl.exe -ErrorAction SilentlyContinue
if (-not $cl) { throw "vcvars64 已执行，但 PATH 里仍没有 cl.exe" }

Write-Host ("cl.exe  = " + $cl.Source)
Write-Host ("cmake   = " + $CMake)
Write-Host ("build   = " + $BuildDir)
Write-Host ("target  = " + $Target + " · " + $Config)

& $CMake --build $BuildDir --config $Config --target $Target
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
Write-Host "BUILD OK"
