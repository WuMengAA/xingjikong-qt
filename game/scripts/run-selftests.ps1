# 跑全曲自检：auto / keys / touch（默认 STANDARD 谱），结果写入 test-results/<mode>.json
param(
    [string]$Exe = '',
    [string]$Diff = 'standard',
    [string[]]$Modes = @('auto', 'keys', 'touch'),
    [int]$TimeoutSec = 170
)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
if (-not $Exe) { $Exe = Join-Path $root 'build\EndfieldRhythm.exe' }
if (-not (Test-Path -LiteralPath $Exe)) { Write-Error "找不到可执行文件：$Exe"; exit 1 }
$outDir = Join-Path $root 'test-results'
New-Item -ItemType Directory -Force -Path $outDir | Out-Null
$env:QT_FORCE_STDERR_LOGGING = '1'

$summary = @()
foreach ($mode in $Modes) {
    $json = Join-Path $outDir "test_$mode.json"
    $err = Join-Path $outDir "test_$mode.err.txt"
    $out = Join-Path $outDir "test_$mode.out.txt"
    Remove-Item -LiteralPath $json -ErrorAction SilentlyContinue
    $p = Start-Process -FilePath $Exe -ArgumentList "--test=$mode --diff=$Diff `"--out=$json`"" -PassThru -RedirectStandardError $err -RedirectStandardOutput $out
    $sw = [Diagnostics.Stopwatch]::StartNew()
    while (-not $p.HasExited -and $sw.Elapsed.TotalSeconds -lt $TimeoutSec) { Start-Sleep -Milliseconds 500 }
    if (-not $p.HasExited) { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue }
    $code = if ($p.HasExited) { $p.ExitCode } else { -1 }
    $res = $null
    if (Test-Path -LiteralPath $json) { $res = Get-Content -LiteralPath $json -Raw -Encoding UTF8 | ConvertFrom-Json }
    $ok = ($code -eq 0) -and $res -and ($res.ok -eq $true)
    $line = if ($res) {
        "{0,-5} exit={1} ok={2} perfect={3} good={4} miss={5} combo={6}/{7} score={8} rank={9} early={10} late={11} videoOk={12}" -f `
            $mode, $code, $res.ok, $res.perfect, $res.good, $res.miss, $res.maxCombo, $res.total, $res.score, $res.rank, $res.early, $res.late, $res.videoOk
    } else { "{0,-5} exit={1} ok=False (no json)" -f $mode, $code }
    Write-Host $line
    $summary += [pscustomobject]@{ mode = $mode; exit = $code; ok = [bool]$ok; result = $res }
}
$failed = @($summary | Where-Object { -not $_.ok })
Write-Host ("SUMMARY: {0}/{1} passed" -f ($summary.Count - $failed.Count), $summary.Count)
if ($failed.Count -gt 0) { exit 1 }
exit 0