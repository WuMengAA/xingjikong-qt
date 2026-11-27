# 星集控 · 云端节点资源表（Stelarith Edge Node · Desktop Status）
#
# 监控对象：生产云端 147.139.166.233 / server.245959623.xyz（阿里云 · 雅加达 轻量应用服务器）
#
# 数据口径：
#   · CPU / 内存 / 磁盘 / 负载 → SSH 到服务器读 /proc（scripts\node-stats.sh）
#   · 服务存活 / 发行版本 → 云端 /health、/api/public/ota（各 1 次 HTTP）
#
# 为什么不用云监控 API：这台是轻量应用服务器，云监控没有对应命名空间
# （acs_swas_dashboard 不存在、acs_ecs_dashboard 无该实例数据），AK 查不到 CPU/内存。
#
# 凭据：密钥登录 root@147.139.166.233（公钥已装进 /root/.ssh/authorized_keys）
#
# 低占用：
#   · 60 秒一巡，一次 SSH + 两次 HTTP，服务器端零部署、无常驻进程
#   · 采集跑在独立 ThreadJob，界面不冻结
#   · 只留最近 12 个采样点画趋势，不落盘
#
# 运行：pwsh -NoProfile -WindowStyle Hidden -File desktop-status.ps1
# 退出：右上「×」或窗口上右键。

$ErrorActionPreference = "Stop"

# DPI 感知必须在建窗之前声明：本机是 200% 缩放，进程若不自报感知，WPF 按 96 DPI 排版、
# 系统再按 200% 放大渲染 —— 窗口只露出左上 1/2 内容，右侧读数全被推到窗外。
Add-Type -TypeDefinition @'
using System.Runtime.InteropServices;
public class DpiSetup {
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int L, T, R, B; }
  [DllImport("user32.dll")] public static extern bool SetProcessDpiAwarenessContext(System.IntPtr v);
  [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
  [DllImport("user32.dll")] public static extern bool SystemParametersInfo(int action, int param, out RECT rc, int winIni);
  [DllImport("user32.dll")] public static extern bool SetWindowPos(System.IntPtr h, System.IntPtr after, int x, int y, int cx, int cy, uint flags);
}
'@
try { [void][DpiSetup]::SetProcessDpiAwarenessContext([IntPtr]::new(-4)) } catch { [void][DpiSetup]::SetProcessDPIAware() }

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
Import-Module ThreadJob -ErrorAction SilentlyContinue

$NodeIp = "147.139.166.233"
$ApiBase = "https://server.245959623.xyz"
$CtrlBase = "https://control.245959623.xyz"
$SshExe = "C:\Windows\System32\OpenSSH\ssh.exe"
$SshUser = "root"
$SshKey = Join-Path $env:USERPROFILE ".ssh\id_ed25519"
$StatsSh = Join-Path $PSScriptRoot "node-stats.sh"

$script:ok = "#31d192"
$script:warn = "#e0a94a"
$script:bad = "#e2595f"

function Get-Brush([string]$hex) {
	$c = [System.Windows.Media.ColorConverter]::ConvertFromString($hex)
	return [System.Windows.Media.SolidColorBrush]::new($c)
}

$probeBlock = {
	param($ip, $api, $user, $key, $sshExe, $statsScript)

	$out = @{}
	$kv = @{}
	$out.at = (Get-Date).ToString("HH:mm:ss")

	# 资源读数：一次 SSH，远端 bash 读 /proc（零部署、无常驻进程）
	$sw = [Diagnostics.Stopwatch]::StartNew()
	try {
		$raw = (& $sshExe -o StrictHostKeyChecking=accept-new -o BatchMode=yes -o LogLevel=ERROR `
				-o ConnectTimeout=12 -i $key "$user@$ip" $statsScript 2>&1) -join "`n"
		$out.ssh = $true
		$out.sshMs = [int]$sw.ElapsedMilliseconds
		foreach ($m in [regex]::Matches($raw, '([A-Z0-9]+)=([0-9.]+)')) { $kv[$m.Groups[1].Value] = [double]$m.Groups[2].Value }
		if ($kv.ContainsKey('CPU')) {
			$out.cpu = $kv['CPU']
			$out.mem = $kv['MEM']
			$out.memTotal = [int]$kv['MT']
			$out.memUsed = [int]$kv['MU']
			$out.disk = $kv['DISK']
			$out.diskTotal = [int]$kv['DT']
			$out.load = $kv['LOAD']
			$out.uptime = [int]$kv['UP']
			$out.ncpu = [int]$kv['NC']
		} else {
			$out.err = "SSH 输出无法解析"
		}
	} catch {
		$out.ssh = $false
		$out.sshMs = [int]$sw.ElapsedMilliseconds
		$out.err = "SSH: " + $_.Exception.Message
	}

	# 服务存活
	try {
		$r = Invoke-WebRequest -Uri "$api/health" -UseBasicParsing -TimeoutSec 12 -ErrorAction Stop
		$out.health = [int]$r.StatusCode
		if (-not $kv.ContainsKey('UP')) {
			$j = $r.Content | ConvertFrom-Json
			$out.uptime = [int]$j.uptimeSec
		}
	} catch { $out.health = 0 }

	# 发行通道
	$out.ota = "取不到"
	try {
		$r = Invoke-WebRequest -Uri "$api/api/public/ota?product=agent" -UseBasicParsing -TimeoutSec 12 -ErrorAction Stop
		$j = $r.Content | ConvertFrom-Json
		$out.ota = if ($j.published -and $j.latest) { "$($j.latest.version)" } else { "未发布" }
	} catch { }

	return $out
}

# ---------- 界面 ----------
# 布局只用「单格 Grid + 水平对齐」叠放，不用 Auto/*/Auto 列宽：
# 列宽在无限宽度父容器下算错过一次（值文本被排到窗口外 1200px），这里彻底避开。
$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="星集控 · 云端节点" Width="452" Height="612"
        WindowStyle="None" AllowsTransparency="True" Background="Transparent"
        ResizeMode="NoResize" ShowInTaskbar="False" Topmost="True"
        FontFamily="Microsoft YaHei UI" UseLayoutRounding="True">
  <Border CornerRadius="16" BorderThickness="1" BorderBrush="#22314a" Margin="12">
    <Border.Effect>
      <DropShadowEffect BlurRadius="26" ShadowDepth="0" Opacity="0.55" Color="#000000"/>
    </Border.Effect>
    <Border.Background>
      <LinearGradientBrush StartPoint="0,0" EndPoint="0.4,1">
        <GradientStop Color="#0e1728" Offset="0"/>
        <GradientStop Color="#0a1120" Offset="1"/>
      </LinearGradientBrush>
    </Border.Background>

    <Grid Margin="24,18,24,16">
      <Grid.RowDefinitions>
        <RowDefinition Height="Auto"/>
        <RowDefinition Height="Auto"/>
        <RowDefinition Height="Auto"/>
        <RowDefinition Height="Auto"/>
        <RowDefinition Height="Auto"/>
        <RowDefinition Height="Auto"/>
      </Grid.RowDefinitions>

      <!-- 抬头 -->
      <Grid Grid.Row="0">
        <StackPanel HorizontalAlignment="Left">
          <TextBlock Text="S T E L A R I T H   ·   E D G E   N O D E"
                     Foreground="#546b87" FontSize="9.5" FontFamily="Consolas"/>
          <TextBlock Text="星集控 · 云端节点" Foreground="#e9f1fb" FontSize="21" FontWeight="SemiBold" Margin="0,7,0,0"/>
          <TextBlock Text="147.139.166.233 · 阿里云 雅加达" Foreground="#6b8099" FontSize="10.5" Margin="0,5,0,0"/>
        </StackPanel>
        <StackPanel HorizontalAlignment="Right" Orientation="Horizontal">
          <TextBlock x:Name="Clock" Text="--:--" Foreground="#8ea3bd" FontSize="15" FontFamily="Consolas" VerticalAlignment="Top" Margin="0,2,14,0"/>
          <TextBlock x:Name="CloseBtn" Text="✕" Foreground="#5d728d" FontSize="14" Padding="4,0,0,0" Cursor="Hand"/>
        </StackPanel>
      </Grid>

      <!-- 总评 -->
      <Border Grid.Row="1" Margin="0,16,0,0" CornerRadius="9" Background="#121e31" BorderThickness="1" BorderBrush="#1b2a41" Padding="14,11">
        <Grid>
          <Ellipse x:Name="VerdictDot" Width="8" Height="8" Fill="#5d728d" HorizontalAlignment="Left" VerticalAlignment="Center"/>
          <StackPanel Margin="19,0,0,0">
            <TextBlock x:Name="Verdict" Text="巡检中" Foreground="#dce8f5" FontSize="14.5" FontWeight="SemiBold"/>
            <TextBlock x:Name="VerdictSub" Text="正在向雅加达节点取数" Foreground="#6b8099" FontSize="10.5" Margin="0,3,0,0"/>
          </StackPanel>
        </Grid>
      </Border>

      <!-- 三块读数 -->
      <Grid Grid.Row="2" Margin="0,14,0,0">
        <Grid.ColumnDefinitions>
          <ColumnDefinition Width="*"/><ColumnDefinition Width="*"/><ColumnDefinition Width="*"/>
        </Grid.ColumnDefinitions>

        <Border Grid.Column="0" Margin="0,0,6,0" CornerRadius="9" Background="#121e31" BorderThickness="1" BorderBrush="#1b2a41" Padding="11,10,11,11">
          <StackPanel>
            <TextBlock Text="C P U" Foreground="#4f6580" FontSize="9" FontFamily="Consolas"/>
            <TextBlock x:Name="CpuPct" Text="—" Foreground="#e9f1fb" FontSize="21" FontWeight="SemiBold" FontFamily="Consolas" Margin="0,6,0,0"/>
            <TextBlock x:Name="CpuSub" Text="待接入" Foreground="#62768f" FontSize="9.5" Margin="0,1,0,0"/>
            <Grid Height="3" Margin="0,9,0,0">
              <Rectangle Fill="#152034" RadiusX="1.5" RadiusY="1.5"/>
              <Rectangle x:Name="CpuBar" Fill="#31d192" HorizontalAlignment="Left" Width="0" RadiusX="1.5" RadiusY="1.5"/>
            </Grid>
          </StackPanel>
        </Border>

        <Border Grid.Column="1" Margin="0,0,6,0" CornerRadius="9" Background="#121e31" BorderThickness="1" BorderBrush="#1b2a41" Padding="11,10,11,11">
          <StackPanel>
            <TextBlock Text="M E M" Foreground="#4f6580" FontSize="9" FontFamily="Consolas"/>
            <TextBlock x:Name="MemPct" Text="—" Foreground="#e9f1fb" FontSize="21" FontWeight="SemiBold" FontFamily="Consolas" Margin="0,6,0,0"/>
            <TextBlock x:Name="MemSub" Text="待接入" Foreground="#62768f" FontSize="9.5" Margin="0,1,0,0"/>
            <Grid Height="3" Margin="0,9,0,0">
              <Rectangle Fill="#152034" RadiusX="1.5" RadiusY="1.5"/>
              <Rectangle x:Name="MemBar" Fill="#31d192" HorizontalAlignment="Left" Width="0" RadiusX="1.5" RadiusY="1.5"/>
            </Grid>
          </StackPanel>
        </Border>

        <Border Grid.Column="2" CornerRadius="9" Background="#121e31" BorderThickness="1" BorderBrush="#1b2a41" Padding="11,10,11,11">
          <StackPanel>
            <TextBlock Text="D I S K" Foreground="#4f6580" FontSize="9" FontFamily="Consolas"/>
            <TextBlock x:Name="DiskPct" Text="—" Foreground="#e9f1fb" FontSize="21" FontWeight="SemiBold" FontFamily="Consolas" Margin="0,6,0,0"/>
            <TextBlock x:Name="DiskSub" Text="30 GB" Foreground="#62768f" FontSize="9.5" Margin="0,1,0,0"/>
            <Grid Height="3" Margin="0,9,0,0">
              <Rectangle Fill="#152034" RadiusX="1.5" RadiusY="1.5"/>
              <Rectangle x:Name="DiskBar" Fill="#31d192" HorizontalAlignment="Left" Width="0" RadiusX="1.5" RadiusY="1.5"/>
            </Grid>
          </StackPanel>
        </Border>
      </Grid>

      <!-- CPU 趋势 -->
      <Border Grid.Row="3" Margin="0,14,0,0" CornerRadius="9" Background="#0d1727" BorderThickness="1" BorderBrush="#16243a" Padding="12,10,12,9">
        <StackPanel>
          <Grid>
            <TextBlock Text="CPU 占用趋势" Foreground="#7d92ab" FontSize="10.5" HorizontalAlignment="Left"/>
            <TextBlock x:Name="TrendRange" Text="—" Foreground="#546b87" FontSize="9.5" FontFamily="Consolas" HorizontalAlignment="Right"/>
          </Grid>
          <Grid Height="44" Margin="0,8,0,5">
            <Polyline x:Name="Spark" Stroke="#31d192" StrokeThickness="1.5" Points=""/>
            <Rectangle Height="1" Fill="#1a2740" VerticalAlignment="Bottom"/>
          </Grid>
          <Grid>
            <TextBlock x:Name="TrendLast" Text="最近 —" Foreground="#c6d4e4" FontSize="10.5" FontFamily="Consolas" HorizontalAlignment="Left"/>
            <TextBlock x:Name="TrendAvg" Text="均值 —" Foreground="#8ea3bd" FontSize="10.5" FontFamily="Consolas" HorizontalAlignment="Center"/>
            <TextBlock x:Name="TrendPeak" Text="峰值 —" Foreground="#8ea3bd" FontSize="10.5" FontFamily="Consolas" HorizontalAlignment="Right"/>
          </Grid>
        </StackPanel>
      </Border>

      <!-- 服务域 -->
      <Grid Grid.Row="4" Margin="0,14,0,0">
        <Grid.RowDefinitions>
          <RowDefinition Height="Auto"/>
          <RowDefinition Height="Auto"/>
          <RowDefinition Height="Auto"/>
        </Grid.RowDefinitions>

        <Grid Grid.Row="0">
          <Ellipse x:Name="DotApi" Width="7" Height="7" Fill="#5d728d" HorizontalAlignment="Left" VerticalAlignment="Center"/>
          <StackPanel Margin="18,0,0,0">
            <TextBlock Text="云端服务" Foreground="#dde7f3" FontSize="13"/>
            <TextBlock x:Name="SubApi" Text="/health · 待采样" Foreground="#62768f" FontSize="10" Margin="0,2,0,0"/>
          </StackPanel>
          <TextBlock x:Name="ValApi" Text="—" Foreground="#8ea3bd" FontSize="12" FontFamily="Consolas" HorizontalAlignment="Right" VerticalAlignment="Center"/>
        </Grid>

        <Grid Grid.Row="1" Margin="0,10,0,0">
          <Ellipse x:Name="DotCtrl" Width="7" Height="7" Fill="#5d728d" HorizontalAlignment="Left" VerticalAlignment="Center"/>
          <StackPanel Margin="18,0,0,0">
            <TextBlock Text="控制台域名" Foreground="#dde7f3" FontSize="13"/>
            <TextBlock x:Name="SubCtrl" Text="control.245959623.xyz" Foreground="#62768f" FontSize="10" Margin="0,2,0,0"/>
          </StackPanel>
          <TextBlock x:Name="ValCtrl" Text="—" Foreground="#8ea3bd" FontSize="12" FontFamily="Consolas" HorizontalAlignment="Right" VerticalAlignment="Center"/>
        </Grid>

        <Grid Grid.Row="2" Margin="0,10,0,0">
          <Ellipse x:Name="DotOta" Width="7" Height="7" Fill="#5d728d" HorizontalAlignment="Left" VerticalAlignment="Center"/>
          <StackPanel Margin="18,0,0,0">
            <TextBlock Text="发行通道" Foreground="#dde7f3" FontSize="13"/>
            <TextBlock Text="/api/public/ota · 被控端" Foreground="#62768f" FontSize="10" Margin="0,2,0,0"/>
          </StackPanel>
          <TextBlock x:Name="ValOta" Text="—" Foreground="#8ea3bd" FontSize="12" FontFamily="Consolas" HorizontalAlignment="Right" VerticalAlignment="Center"/>
        </Grid>
      </Grid>

      <!-- 页脚 -->
      <Grid Grid.Row="5" Margin="0,14,0,0">
        <Rectangle Height="1" Fill="#18263c" VerticalAlignment="Top"/>
        <Grid Margin="0,11,0,0">
          <TextBlock x:Name="Foot" Text="等待首轮取数" Foreground="#4a5f79" FontSize="9.5" FontFamily="Consolas" HorizontalAlignment="Left"/>
          <TextBlock x:Name="FootRight" Text="60 秒一巡 · 右键退出" Foreground="#3d5069" FontSize="9.5" FontFamily="Consolas" HorizontalAlignment="Right"/>
        </Grid>
      </Grid>
    </Grid>
  </Border>
</Window>
'@

$reader = [System.Xml.XmlReader]::Create([System.IO.StringReader]::new($xaml))
$win = [System.Windows.Markup.XamlReader]::Load($reader)

$n = @{}
foreach ($k in "Clock", "CloseBtn", "VerdictDot", "Verdict", "VerdictSub",
	"CpuPct", "CpuSub", "CpuBar", "MemPct", "MemSub", "MemBar", "DiskPct", "DiskSub", "DiskBar",
	"Spark", "TrendRange", "TrendLast", "TrendAvg", "TrendPeak",
	"DotApi", "SubApi", "ValApi", "DotCtrl", "SubCtrl", "ValCtrl", "DotOta", "ValOta",
	"Foot", "FootRight") {
	$n[$k] = $win.FindName($k)
}

$script:hist = @()      # 最近 12 个 CPU 采样（%）
$script:countdown = 0
$script:job = $null

function Get-Tone([double]$v) {
	if ($v -ge 85) { return "[bad]" }
	if ($v -ge 60) { return "[warn]" }
	return "[ok]"
}
function Set-Bar($bar, [double]$pct) {
	$pct = [math]::Max(0, [math]::Min(100, $pct))
	$bar.Width = [math]::Round(108 * $pct / 100)
	$bar.Fill = Get-Brush $(if ($pct -ge 85) { $script:bad } elseif ($pct -ge 60) { $script:warn } else { $script:ok })
}
function Set-Read($pctName, $subName, $barName, $pct, [string]$sub, [string]$fallbackSub) {
	if ($null -eq $pct) {
		$n[$pctName].Text = "—"
		$n[$pctName].Foreground = Get-Brush "#5d728d"
		$n[$subName].Text = $fallbackSub
		$n[$barName].Width = 0
		return
	}
	$v = [math]::Round([double]$pct)
	$n[$pctName].Text = "$v%"
	$tone = if ($v -ge 85) { $script:bad } elseif ($v -ge 60) { $script:warn } else { $script:ok }
	$n[$pctName].Foreground = Get-Brush $tone
	$n[$subName].Text = $sub
	Set-Bar $n[$barName] $v
}

function Draw-Trend {
	$pts = $script:hist
	$n["Spark"].Points.Clear()
	if ($pts.Count -lt 2) { return }
	$w = 356.0
	$h = 40.0
	$min = ($pts | Measure-Object -Minimum).Minimum
	$max = ($pts | Measure-Object -Maximum).Maximum
	if ($max -eq $min) { $max = $min + 1 }
	$step = $w / ($pts.Count - 1)
	for ($i = 0; $i -lt $pts.Count; $i++) {
		$x = $i * $step
		$y = $h - (($pts[$i] - $min) / ($max - $min)) * $h
		[void]$n["Spark"].Points.Add([System.Windows.Point]::new($x, $y))
	}
	$n["TrendRange"].Text = "低 $([int]$min)% · 高 $([int]$max)%"
}

function Apply-Result($d) {
	$issues = New-Object System.Collections.Generic.List[string]

	# —— 资源读数 ——
	$cpu = $d.cpu
	$mem = $d.mem
	$disk = $d.disk
	$ncpu = if ($d.ncpu) { $d.ncpu } else { 2 }
	Set-Read "CpuPct" "CpuSub" "CpuBar" $cpu "$ncpu vCPU" "无数据"
	Set-Read "MemPct" "MemSub" "MemBar" $mem "内存占用" "无数据"
	Set-Read "DiskPct" "DiskSub" "DiskBar" $disk "磁盘占用" "无数据"

	if ($null -ne $cpu) { $n["CpuSub"].Text = "$ncpu vCPU · 负载 $($d.load)" }
	if ($null -ne $mem -and $d.memTotal) { $n["MemSub"].Text = "$($d.memUsed) / $($d.memTotal) MB" }
	if ($null -ne $disk -and $d.diskTotal) { $n["DiskSub"].Text = "根分区 $($d.diskTotal) GB" }

	# —— 服务 ——
	if ($d.health -eq 200) {
		$n["DotApi"].Fill = Get-Brush $script:ok
		$n["ValApi"].Text = "在线"
		$n["ValApi"].Foreground = Get-Brush $script:ok
		$n["SubApi"].Text = if ($d.ssh) { "SSH 采集 $($d.sshMs) ms" } else { "/health 200" }
	} else {
		$n["DotApi"].Fill = Get-Brush $script:bad
		$n["ValApi"].Text = "失联"
		$n["ValApi"].Foreground = Get-Brush $script:bad
		$n["SubApi"].Text = "/health 无应答"
		$issues.Add("云端服务") | Out-Null
	}

	try {
		$sw = [Diagnostics.Stopwatch]::StartNew()
		$r = Invoke-WebRequest -Uri "$CtrlBase/health" -UseBasicParsing -TimeoutSec 10 -ErrorAction Stop
		$n["DotCtrl"].Fill = Get-Brush $script:ok
		$n["ValCtrl"].Text = "通达"
		$n["ValCtrl"].Foreground = Get-Brush $script:ok
		$n["SubCtrl"].Text = "control.* · $([int]$sw.ElapsedMilliseconds) ms"
	} catch {
		$n["DotCtrl"].Fill = Get-Brush $script:bad
		$n["ValCtrl"].Text = "中断"
		$n["ValCtrl"].Foreground = Get-Brush $script:bad
		$n["SubCtrl"].Text = "control.* 无应答"
		$issues.Add("控制台域名") | Out-Null
	}

	if ("$($d.ota)" -match '^\d') {
		$n["DotOta"].Fill = Get-Brush $script:ok
		$n["ValOta"].Text = "v$($d.ota)"
		$n["ValOta"].Foreground = Get-Brush $script:ok
	} else {
		$n["DotOta"].Fill = Get-Brush $script:warn
		$n["ValOta"].Text = "$($d.ota)"
		$n["ValOta"].Foreground = Get-Brush $script:warn
	}

	# —— 趋势 ——
	if ($null -ne $cpu) {
		$script:hist += [int][math]::Round($cpu)
		if ($script:hist.Count -gt 12) { $script:hist = $script:hist[($script:hist.Count - 12)..($script:hist.Count - 1)] }
		Draw-Trend
		$n["TrendLast"].Text = "最近 $([int][math]::Round($cpu))%"
		$n["TrendAvg"].Text = "均值 $([int][math]::Round(($script:hist | Measure-Object -Average).Average))%"
		$n["TrendPeak"].Text = "峰值 $([int]($script:hist | Measure-Object -Maximum).Maximum)%"
	}

	# —— 总评 ——
	$total = if ($null -ne $cpu -and $null -ne $mem) { "$([int][math]::Round($cpu))% CPU · $([int][math]::Round($mem))% 内存" } else { "资源数据未接入" }
	if ($d.err -and $null -eq $cpu) {
		$n["Verdict"].Text = "取数失败"
		$n["Verdict"].Foreground = Get-Brush "#e0a94a"
		$n["VerdictDot"].Fill = Get-Brush $script:bad
		$n["VerdictSub"].Text = "$($d.err)"
	} elseif ($issues.Count -gt 0) {
		$n["Verdict"].Text = "$($issues.Count) 项需处置"
		$n["Verdict"].Foreground = Get-Brush "#f2d7a6"
		$n["VerdictDot"].Fill = Get-Brush $script:warn
		$n["VerdictSub"].Text = ($issues -join " · ")
	} else {
		$n["Verdict"].Text = "节点在线 · 负载正常"
		$n["Verdict"].Foreground = Get-Brush "#dce8f5"
		$n["VerdictDot"].Fill = Get-Brush $script:ok
		$n["VerdictSub"].Text = $total
	}

	if ($d.err) { $n["FootRight"].Text = "取数异常 · 60 秒重试" }
	else { $n["FootRight"].Text = "60 秒一巡 · 右键退出" }

	$n["Clock"].Text = (Get-Date).ToString("HH:mm")
	$n["Foot"].Text = "巡检 $($d.at)"

	if ($null -ne $cpu -and $script:hist.Count -lt 2) { $script:countdown = 0 }
}

function Start-Probe {
	if ($script:job) { return }
	$statsScript = ((Get-Content -LiteralPath $StatsSh -Raw) -replace "`r", "").TrimEnd()
	$n["Foot"].Text = "取数中"
	$script:job = Start-ThreadJob -ScriptBlock $probeBlock -ArgumentList $NodeIp, $ApiBase, $SshUser, $SshKey, $SshExe, $statsScript
	$script:countdown = 60
}

$timer = [System.Windows.Threading.DispatcherTimer]::new()
$timer.Interval = [TimeSpan]::FromSeconds(1)
$timer.Add_Tick({
	try {
		if ($script:job -and $script:job.State -eq "Completed") {
			$d = Receive-Job -Job $script:job -ErrorAction SilentlyContinue
			Remove-Job -Job $script:job -Force -ErrorAction SilentlyContinue
			$script:job = $null
			if ($d) { Apply-Result $d }
		} elseif ($script:job -and $script:job.State -eq "Failed") {
			$msg = $(try { Receive-Job -Job $script:job -ErrorAction Stop } catch { "$($_.Exception.Message)" })
			Remove-Job -Job $script:job -Force -ErrorAction SilentlyContinue
			$script:job = $null
			$n["Verdict"].Text = "取数失败"
			$n["VerdictSub"].Text = if ($msg.Length -gt 60) { $msg.Substring(0, 60) } else { $msg }
			$n["VerdictDot"].Fill = Get-Brush $script:bad
			$n["FootRight"].Text = "60 秒重试"
			$script:countdown = 60
		} else {
			if ($script:countdown -gt 0) {
				$script:countdown--
				if (-not $script:job -and $script:countdown -eq 0) { Start-Probe }
			} elseif (-not $script:job) {
				Start-Probe
			}
		}
		$n["Clock"].Text = (Get-Date).ToString("HH:mm")
	} catch { }
})
$timer.Start()

$win.Add_MouseLeftButtonDown({ param($s, $e) if ($e.ButtonState -eq "Pressed") { $win.DragMove() } })
$win.Add_MouseRightButtonUp({ $win.Close() })
$n["CloseBtn"].Add_MouseLeftButtonDown({ $win.Close() })
$win.Add_Closed({ [System.Windows.Threading.Dispatcher]::CurrentDispatcher.InvokeShutdown() })

$win.Add_Loaded({
		# 直接按物理像素把窗口摆到工作区右下角：WPF 的 Left/Top 是 DIP，
		# 而 SystemParameters.WorkArea 在这台 150% 缩放的机器上会给出物理值，换算过两次都错位。
		$hSrc = [System.Windows.Interop.WindowInteropHelper]::new($win)
		$hwnd = $hSrc.Handle
		$s = 1.0
		$src = [System.Windows.PresentationSource]::FromVisual($win)
		if ($src -and $src.CompositionTarget) { $s = $src.CompositionTarget.TransformToDevice.M11 }
		if ($s -le 0) { $s = 1.0 }
		$rc = [DpiSetup+RECT]::new()
		$ok = [DpiSetup]::SystemParametersInfo(0x0030, 0, [ref]$rc, 0)
		if ($ok -and $hwnd -ne [IntPtr]::Zero) {
			$w = [int]($win.Width * $s)
			$h = [int]($win.Height * $s)
			$x = $rc.R - $w - 32
			$y = $rc.B - $h - 32
			[void][DpiSetup]::SetWindowPos($hwnd, [IntPtr]::new(-1), $x, $y, 0, 0, 0x0011)
		}
		Start-Probe
	})

$win.Show()
[System.Windows.Threading.Dispatcher]::Run() | Out-Null
