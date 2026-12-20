<#
.SYNOPSIS
  DayPulse 真机快照：检查前台包 -> 导出 uiautomator XML + 可选二进制安全 PNG 截图 -> 输出压缩 JSON 摘要。

.EXAMPLE
  pwsh -NoProfile -File scripts/device-snap.ps1 -Serial <YOUR_DEVICE_SERIAL> -OutDir .tmp-device/v1 -Tag home
#>
[CmdletBinding()]
param(
  [string]$Serial = '',
  [string]$OutDir = '.tmp-device/snap',
  [string]$Tag = 'snap',
  [switch]$SkipScreenshot,
  [switch]$AllowAnyPackage
)

$ErrorActionPreference = 'Stop'
if ($PSVersionTable.PSVersion.Major -lt 7) {
  [Console]::Error.WriteLine('[device-snap] 需要 PowerShell 7+（请用 pwsh -NoProfile -File scripts/device-snap.ps1 ...）')
  exit 4
}
. (Join-Path $PSScriptRoot 'device-common.ps1')

$sw = [System.Diagnostics.Stopwatch]::StartNew()
$status = Get-DayPulseDeviceStatus -Serial $Serial

if ($status.FocusUnknown) {
  [Console]::Error.WriteLine('[device-snap] 前台包未取到（可能熄屏/锁屏），禁止继续操作。')
  exit 3
}
if (-not $AllowAnyPackage -and -not $status.IsTargetApp) {
  [Console]::Error.WriteLine("[device-snap] 当前前台为 $($status.FocusPackage)，并非 $($script:DayPulsePackageId)；加 -AllowAnyPackage 可放行。")
  exit 2
}

if (-not (Test-Path -LiteralPath $OutDir)) {
  New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
}
$xmlOut = Join-Path $OutDir "$Tag.xml"
$dump = Get-UiDump -Serial $Serial -OutXmlPath $xmlOut

$shot = $null
if (-not $SkipScreenshot) {
  $pngOut = Join-Path $OutDir "$Tag.png"
  $shot = Save-ScreenShot -Serial $Serial -OutPngPath $pngOut
}
$sw.Stop()

$summary = [ordered]@{
  xmlPath      = $dump.XmlPath
  pngPath      = if ($shot) { $shot.Path } else { $null }
  pngBytes     = if ($shot) { $shot.Bytes } else { 0 }
  pngW         = if ($shot) { $shot.Width } else { 0 }
  pngH         = if ($shot) { $shot.Height } else { 0 }
  nodes        = $dump.NodeCount
  package      = $dump.TopPackage
  focusPackage = $status.FocusPackage
  nightMode    = $status.NightMode
  elapsedMs    = [int]$sw.ElapsedMilliseconds
}
Write-Output ($summary | ConvertTo-Json -Depth 4 -Compress)
exit 0
