<#
.SYNOPSIS
  DayPulse 真机动作封装：预检前台 -> 当帧取 bounds 像素中心 -> tap / longpress / back -> 点后重 dump 校验。

.EXAMPLE
  pwsh -NoProfile -File scripts/device-act.ps1 -Serial <YOUR_DEVICE_SERIAL> -Label "打卡：出门" -Verify "已记录 出门"
#>
[CmdletBinding()]
param(
  [string]$Serial = '',
  [string]$Label = '',
  [ValidateSet('tap', 'longpress', 'back')][string]$Action = 'tap',
  [string]$Verify = '',
  [string]$OutDir = '',
  [string]$Tag = 'act',
  [int]$SettleMs = 600,
  [switch]$ExactOnly,
  [switch]$AllowAnyPackage
)

$ErrorActionPreference = 'Stop'
if ($PSVersionTable.PSVersion.Major -lt 7) {
  [Console]::Error.WriteLine('[device-act] 需要 PowerShell 7+（请用 pwsh -NoProfile -File scripts/device-act.ps1 ...）')
  exit 4
}
. (Join-Path $PSScriptRoot 'device-common.ps1')

if (($Action -eq 'tap' -or $Action -eq 'longpress') -and [string]::IsNullOrWhiteSpace($Label)) {
  throw "Action=$Action 时必须提供 -Label。"
}

$status = Get-DayPulseDeviceStatus -Serial $Serial
if ($status.FocusUnknown) {
  [Console]::Error.WriteLine('[device-act] 前台包未取到（可能熄屏/锁屏），禁止执行注入动作。')
  exit 3
}
if (-not $AllowAnyPackage -and -not $status.IsTargetApp) {
  [Console]::Error.WriteLine("[device-act] 当前前台为 $($status.FocusPackage)，并非 $($script:DayPulsePackageId)；加 -AllowAnyPackage 可放行。")
  exit 2
}

$useTemp = [string]::IsNullOrWhiteSpace($OutDir)
$workDir = if ($useTemp) {
  Join-Path ([System.IO.Path]::GetTempPath()) ("dp-act-" + [guid]::NewGuid().ToString('N'))
} else {
  $OutDir
}
if (-not (Test-Path -LiteralPath $workDir)) {
  New-Item -ItemType Directory -Force -Path $workDir | Out-Null
}

try {
  $beforeXml = Join-Path $workDir "$Tag-before.xml"
  $afterXml = Join-Path $workDir "$Tag-after.xml"
  $beforeDump = Get-UiDump -Serial $Serial -OutXmlPath $beforeXml

  $matchedBounds = $null
  $centerObj = $null
  $tapInfo = $null

  if ($Action -eq 'tap' -or $Action -eq 'longpress') {
    $matched = @(Find-NodeByLabel -Nodes $beforeDump.Nodes -Label $Label -AllowSubstring -ExactOnly:$ExactOnly)
    if ($matched.Count -eq 0) {
      throw "当帧节点中未找到目标 '$Label'（共 $($beforeDump.NodeCount) 节点）。"
    }
    if ($matched.Count -gt 1 -and -not $ExactOnly) {
      [Console]::Error.WriteLine("[device-act] [WARN] 子串匹配到 $($matched.Count) 个节点，取第一个；建议加 -ExactOnly。")
    }
    $target = $matched[0]
    $matchedBounds = $target.Bounds
    $cx = [int]$target.Cx
    $cy = [int]$target.Cy
    $centerObj = [ordered]@{ x = $cx; y = $cy }

    $adbArgs = if ($Action -eq 'longpress') {
      @('shell', 'input', 'swipe', "$cx", "$cy", "$cx", "$cy", '700')
    } else {
      @('shell', 'input', 'tap', "$cx", "$cy")
    }
    $actRes = Invoke-AdbRaw -Serial $Serial -ArgList $adbArgs
    $tapInfo = [ordered]@{
      action   = $Action
      command  = $actRes.Command
      exitCode = $actRes.ExitCode
    }
    if ($actRes.ExitCode -ne 0) {
      throw "$Action $cx $cy 失败 (exit=$($actRes.ExitCode)): $($actRes.StdErr)"
    }
  } else {
    $backRes = Invoke-AdbRaw -Serial $Serial -ArgList @('shell', 'input', 'keyevent', '4')
    $tapInfo = [ordered]@{
      action   = 'back'
      command  = $backRes.Command
      exitCode = $backRes.ExitCode
    }
    if ($backRes.ExitCode -ne 0) {
      throw "input keyevent 4 失败 (exit=$($backRes.ExitCode)): $($backRes.StdErr)"
    }
  }

  if ($SettleMs -gt 0) {
    Start-Sleep -Milliseconds $SettleMs
  }

  $afterDump = Get-UiDump -Serial $Serial -OutXmlPath $afterXml

  $verified = $null
  $verifyMatches = 0
  if (-not [string]::IsNullOrWhiteSpace($Verify)) {
    $vNodes = @(Find-NodeByLabel -Nodes $afterDump.Nodes -Label $Verify -AllowSubstring)
    $verifyMatches = $vNodes.Count
    $verified = ($verifyMatches -gt 0)
  }

  $result = [ordered]@{
    label         = if ($Label) { $Label } else { '[KEYCODE_BACK]' }
    bounds        = $matchedBounds
    center        = $centerObj
    action        = $tapInfo
    before        = [ordered]@{
      package = $beforeDump.TopPackage
      nodes   = $beforeDump.NodeCount
      xmlPath = if ($useTemp) { $null } else { $beforeDump.XmlPath }
    }
    after         = [ordered]@{
      package = $afterDump.TopPackage
      nodes   = $afterDump.NodeCount
      xmlPath = if ($useTemp) { $null } else { $afterDump.XmlPath }
    }
    verified      = $verified
    verifyLabel   = if ($Verify) { $Verify } else { $null }
    verifyMatches = $verifyMatches
  }

  Write-Output ($result | ConvertTo-Json -Depth 5 -Compress)
  if ($verified -eq $false) {
    exit 1
  }
  exit 0
} finally {
  if ($useTemp -and (Test-Path -LiteralPath $workDir)) {
    Remove-Item -LiteralPath $workDir -Recurse -Force -ErrorAction SilentlyContinue
  }
}
