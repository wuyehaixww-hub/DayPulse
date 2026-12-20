<#
.SYNOPSIS
  DayPulse 真机自动化共用函数库（配合 device-snap.ps1 / device-act.ps1）。

.DESCRIPTION
  契约：
  1. 必须使用 PowerShell 7+（pwsh）运行；优先读取 $env:ADB_PATH、$env:ANDROID_HOME / $env:ANDROID_SDK_ROOT 或 PATH 中的 adb。
  2. 坐标一律取当帧 uiautomator bounds 像素中心 -> adb shell input tap cx cy。
  3. XML 一律 adb pull 到本地后用 UTF-8 读取并转 [xml]。
  4. 截图通过 ProcessStartInfo.StandardOutput.BaseStream 二进制直写 PNG 并校验魔数与 IHDR。
#>

$script:DayPulsePackageId = if ($env:DAYPULSE_PACKAGE_ID) { $env:DAYPULSE_PACKAGE_ID } else { 'io.github.wuyehaixww.daypulse' }

function Get-AdbExePath {
  $candidates = @()
  if ($env:ADB_PATH) { $candidates += $env:ADB_PATH }
  if ($env:ANDROID_HOME) { $candidates += (Join-Path $env:ANDROID_HOME 'platform-tools\adb.exe') }
  if ($env:ANDROID_SDK_ROOT) { $candidates += (Join-Path $env:ANDROID_SDK_ROOT 'platform-tools\adb.exe') }
  foreach ($path in $candidates) {
    if ($path -and (Test-Path -LiteralPath $path)) {
      return $path
    }
  }
  $cmd = Get-Command 'adb.exe' -ErrorAction SilentlyContinue
  if (-not $cmd) { $cmd = Get-Command 'adb' -ErrorAction SilentlyContinue }
  if (-not $cmd) {
    throw "找不到 adb，请设置 ADB_PATH / ANDROID_HOME / ANDROID_SDK_ROOT 或将 platform-tools 加入 PATH。"
  }
  return $cmd.Source
}

function Invoke-AdbRaw {
  param(
    [string]$Serial = '',
    [Parameter(Mandatory = $true)][string[]]$ArgList
  )
  $adb = Get-AdbExePath
  $fullArgs = @()
  if ($Serial) { $fullArgs += @('-s', $Serial) }
  $fullArgs += $ArgList

  $psi = [System.Diagnostics.ProcessStartInfo]::new()
  $psi.FileName = $adb
  $psi.UseShellExecute = $false
  $psi.RedirectStandardOutput = $true
  $psi.RedirectStandardError = $true
  $psi.CreateNoWindow = $true
  $psi.StandardOutputEncoding = [System.Text.Encoding]::UTF8
  $psi.StandardErrorEncoding = [System.Text.Encoding]::UTF8
  foreach ($a in $fullArgs) { [void]$psi.ArgumentList.Add($a) }

  $proc = [System.Diagnostics.Process]::Start($psi)
  $stdout = $proc.StandardOutput.ReadToEnd()
  $stderr = $proc.StandardError.ReadToEnd()
  $proc.WaitForExit()
  return [pscustomobject]@{
    ExitCode = [int]$proc.ExitCode
    StdOut   = $stdout
    StdErr   = $stderr
    Command  = "$adb $($fullArgs -join ' ')"
  }
}

function Get-FocusPackage {
  param([string]$Serial = '')
  $calls = @(
    @('shell', 'dumpsys', 'window'),
    @('shell', 'dumpsys', 'activity', 'activities')
  )
  $patterns = @('mCurrentFocus', 'mFocusedApp', 'mResumedActivity', 'topResumedActivity')
  foreach ($call in $calls) {
    $res = Invoke-AdbRaw -Serial $Serial -ArgList $call
    if ($res.ExitCode -ne 0) { continue }
    $lines = $res.StdOut -split "`r?`n"
    foreach ($p in $patterns) {
      $matchedLine = $lines | Where-Object { $_ -match $p } | Select-Object -First 1
      if (-not $matchedLine) { continue }
      if ($matchedLine -match '([A-Za-z][A-Za-z0-9_]*(?:\.[A-Za-z0-9_]+)+)/') {
        return $Matches[1]
      }
    }
  }
  return ''
}

function Get-DayPulseDeviceStatus {
  param([string]$Serial = '')

  $focus = Get-FocusPackage -Serial $Serial
  $pkgRes = Invoke-AdbRaw -Serial $Serial -ArgList @('shell', 'dumpsys', 'package', $script:DayPulsePackageId)
  $pkgOut = $pkgRes.StdOut -split "`r?`n"
  $versionName = ($pkgOut | Where-Object { $_ -match 'versionName=' } | Select-Object -First 1)
  $versionCode = ($pkgOut | Where-Object { $_ -match 'versionCode=' } | Select-Object -First 1)
  $lastUpdate = ($pkgOut | Where-Object { $_ -match 'lastUpdateTime=' } | Select-Object -First 1)

  $fontScale = (Invoke-AdbRaw -Serial $Serial -ArgList @('shell', 'settings', 'get', 'system', 'font_scale')).StdOut.Trim()
  $wmSize = (Invoke-AdbRaw -Serial $Serial -ArgList @('shell', 'wm', 'size')).StdOut.Trim()
  $uiMode = (Invoke-AdbRaw -Serial $Serial -ArgList @('shell', 'cmd', 'uimode', 'night')).StdOut.Trim()

  return [pscustomobject]@{
    FocusPackage = $focus
    FocusUnknown = [string]::IsNullOrWhiteSpace($focus)
    IsTargetApp  = ($focus -eq $script:DayPulsePackageId)
    Installed    = ($null -ne $versionName)
    VersionName  = if ($versionName) { $versionName.Trim() } else { '' }
    VersionCode  = if ($versionCode) { $versionCode.Trim() } else { '' }
    LastUpdate   = if ($lastUpdate) { $lastUpdate.Trim() } else { '' }
    FontScale    = $fontScale
    WmSize       = $wmSize
    NightMode    = $uiMode
  }
}

function Get-NodeCenter {
  param([Parameter(Mandatory = $true)][string]$Bounds)
  if ($Bounds -notmatch '^\[(\d+),(\d+)\]\[(\d+),(\d+)\]$') {
    throw "无效 bounds 格式: $Bounds"
  }
  $x1 = [int]$Matches[1]
  $y1 = [int]$Matches[2]
  $x2 = [int]$Matches[3]
  $y2 = [int]$Matches[4]
  return [pscustomobject]@{
    X1 = $x1
    Y1 = $y1
    X2 = $x2
    Y2 = $y2
    Cx = [int](($x1 + $x2) / 2)
    Cy = [int](($y1 + $y2) / 2)
  }
}

function ConvertFrom-UiXml {
  param([Parameter(Mandatory = $true)][xml]$Document)
  $xmlNodes = $Document.SelectNodes('//node')
  $list = [System.Collections.Generic.List[object]]::new()
  $topPkg = ''
  $idx = 0
  foreach ($xn in $xmlNodes) {
    $pkg = [string]$xn.GetAttribute('package')
    if (-not $topPkg -and $pkg) { $topPkg = $pkg }
    $boundsStr = [string]$xn.GetAttribute('bounds')
    if ($boundsStr -notmatch '^\[(\d+),(\d+)\]\[(\d+),(\d+)\]$') { continue }
    $center = Get-NodeCenter -Bounds $boundsStr
    $list.Add([pscustomobject]@{
      Index       = $idx
      Package     = $pkg
      Class       = [string]$xn.GetAttribute('class')
      Text        = [string]$xn.GetAttribute('text')
      ContentDesc = [string]$xn.GetAttribute('content-desc')
      ResourceId  = [string]$xn.GetAttribute('resource-id')
      Clickable   = ([string]$xn.GetAttribute('clickable') -eq 'true')
      Enabled     = ([string]$xn.GetAttribute('enabled') -eq 'true')
      Bounds      = $boundsStr
      X1          = $center.X1
      Y1          = $center.Y1
      X2          = $center.X2
      Y2          = $center.Y2
      Cx          = [int]$center.Cx
      Cy          = [int]$center.Cy
    })
    $idx++
  }
  return [pscustomobject]@{
    Nodes      = $list.ToArray()
    NodeCount  = $list.Count
    TopPackage = $topPkg
  }
}

function Get-UiDump {
  param(
    [string]$Serial = '',
    [Parameter(Mandatory = $true)][string]$OutXmlPath,
    [int]$MaxAttempts = 5,
    [int]$RetryDelayMs = 700
  )
  $outDir = Split-Path -Parent $OutXmlPath
  if ($outDir -and -not (Test-Path -LiteralPath $outDir)) {
    New-Item -ItemType Directory -Force -Path $outDir | Out-Null
  }

  $remoteXml = '/sdcard/_dp_ui.xml'
  $lastErr = ''
  try {
    for ($attempt = 1; $attempt -le $MaxAttempts; $attempt++) {
      $dumpRes = Invoke-AdbRaw -Serial $Serial -ArgList @('shell', 'uiautomator', 'dump', $remoteXml)
      if ($dumpRes.ExitCode -eq 0) {
        $pullRes = Invoke-AdbRaw -Serial $Serial -ArgList @('pull', $remoteXml, $OutXmlPath)
        if ($pullRes.ExitCode -eq 0 -and (Test-Path -LiteralPath $OutXmlPath)) {
          $raw = Get-Content -LiteralPath $OutXmlPath -Encoding UTF8 -Raw
          if ($raw -and $raw -match '<node') {
            try {
              [xml]$doc = $raw
              $parsed = ConvertFrom-UiXml -Document $doc
              if ($parsed.NodeCount -gt 0) {
                return [pscustomobject]@{
                  XmlPath    = (Resolve-Path -LiteralPath $OutXmlPath).Path
                  RawXml     = $raw
                  Document   = $doc
                  Nodes      = $parsed.Nodes
                  NodeCount  = $parsed.NodeCount
                  TopPackage = $parsed.TopPackage
                  Attempts   = $attempt
                }
              }
            } catch {
              $lastErr = "XML 解析失败: $($_.Exception.Message)"
            }
          } else {
            $lastErr = 'XML 内容不含 <node'
          }
        } else {
          $lastErr = "adb pull 失败 (exit=$($pullRes.ExitCode)): $($pullRes.StdErr)"
        }
      } else {
        $lastErr = "uiautomator dump 失败 (exit=$($dumpRes.ExitCode)): $($dumpRes.StdOut) $($dumpRes.StdErr)".Trim()
      }

      if ($attempt -lt $MaxAttempts) {
        Start-Sleep -Milliseconds $RetryDelayMs
      }
    }
    throw "Get-UiDump 失败（已重试 $MaxAttempts 次）: $lastErr"
  } finally {
    [void](Invoke-AdbRaw -Serial $Serial -ArgList @('shell', 'rm', '-f', $remoteXml))
  }
}

function Test-PngFile {
  param([Parameter(Mandatory = $true)][string]$PngPath)
  if (-not (Test-Path -LiteralPath $PngPath)) {
    throw "PNG 文件不存在: $PngPath"
  }
  $bytes = [System.IO.File]::ReadAllBytes($PngPath)
  if ($bytes.Length -lt 24) {
    throw "PNG 字节数过短 ($($bytes.Length) B): $PngPath"
  }
  $sig = @(0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A)
  for ($i = 0; $i -lt 8; $i++) {
    if ($bytes[$i] -ne $sig[$i]) {
      $hex = (($bytes[0..7] | ForEach-Object { $_.ToString('X2') }) -join ' ')
      throw "PNG 魔数校验失败（实得 $hex）: $PngPath"
    }
  }
  $ihdrTag = [System.Text.Encoding]::ASCII.GetString($bytes, 12, 4)
  if ($ihdrTag -ne 'IHDR') {
    throw "PNG IHDR 块缺失（实得 '$ihdrTag'）: $PngPath"
  }
  $w = ([uint32]$bytes[16] -shl 24) -bor ([uint32]$bytes[17] -shl 16) -bor ([uint32]$bytes[18] -shl 8) -bor [uint32]$bytes[19]
  $h = ([uint32]$bytes[20] -shl 24) -bor ([uint32]$bytes[21] -shl 16) -bor ([uint32]$bytes[22] -shl 8) -bor [uint32]$bytes[23]
  if ($w -le 0 -or $h -le 0) {
    throw "PNG 尺寸非法 (${w}x${h}): $PngPath"
  }
  return [pscustomobject]@{
    Path   = (Resolve-Path -LiteralPath $PngPath).Path
    Bytes  = [int]$bytes.Length
    Width  = [int]$w
    Height = [int]$h
    Magic  = '89 50 4E 47'
  }
}

function Save-ScreenShot {
  param(
    [string]$Serial = '',
    [Parameter(Mandatory = $true)][string]$OutPngPath
  )
  $outDir = Split-Path -Parent $OutPngPath
  if ($outDir -and -not (Test-Path -LiteralPath $outDir)) {
    New-Item -ItemType Directory -Force -Path $outDir | Out-Null
  }

  $adb = Get-AdbExePath
  $psi = [System.Diagnostics.ProcessStartInfo]::new()
  $psi.FileName = $adb
  $psi.UseShellExecute = $false
  $psi.RedirectStandardOutput = $true
  $psi.RedirectStandardError = $true
  $psi.CreateNoWindow = $true
  if ($Serial) {
    [void]$psi.ArgumentList.Add('-s')
    [void]$psi.ArgumentList.Add($Serial)
  }
  [void]$psi.ArgumentList.Add('exec-out')
  [void]$psi.ArgumentList.Add('screencap')
  [void]$psi.ArgumentList.Add('-p')

  $proc = [System.Diagnostics.Process]::Start($psi)
  $fs = [System.IO.File]::Create($OutPngPath)
  try {
    $proc.StandardOutput.BaseStream.CopyTo($fs)
  } finally {
    $fs.Dispose()
  }
  $stderr = $proc.StandardError.ReadToEnd()
  $proc.WaitForExit()

  if ($proc.ExitCode -ne 0) {
    if (Test-Path -LiteralPath $OutPngPath) { Remove-Item -LiteralPath $OutPngPath -Force }
    throw "adb exec-out screencap 失败 (exit=$($proc.ExitCode)): $stderr"
  }
  return Test-PngFile -PngPath $OutPngPath
}

function Find-NodeByLabel {
  param(
    [Parameter(Mandatory = $true)][object[]]$Nodes,
    [Parameter(Mandatory = $true)][string]$Label,
    [switch]$AllowSubstring,
    [switch]$ExactOnly
  )
  $exact = @($Nodes | Where-Object { $_.ContentDesc -eq $Label -or $_.Text -eq $Label })
  if ($exact.Count -gt 0) {
    return @($exact | Sort-Object @{ Expression = { $_.Clickable }; Descending = $true }, @{ Expression = { $_.Cy }; Ascending = $true })
  }
  if ($AllowSubstring -and -not $ExactOnly) {
    $sub = @($Nodes | Where-Object {
      ($_.ContentDesc -and $_.ContentDesc.Contains($Label)) -or
      ($_.Text -and $_.Text.Contains($Label))
    })
    if ($sub.Count -gt 0) {
      return @($sub | Sort-Object @{ Expression = { $_.Clickable }; Descending = $true }, @{ Expression = { $_.Cy }; Ascending = $true })
    }
  }
  return @()
}
