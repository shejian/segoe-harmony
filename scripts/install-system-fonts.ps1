<#
  install-system-fonts.ps1 —— 必须以管理员身份运行
  读取 build\manifest.json，把伪装字体复制到 C:\Windows\Fonts，并把
  HKLM\...\Fonts 中 Segoe UI / Segoe UI Variable 的注册表指向改为伪装字体。
  不覆盖任何原始系统字体文件。

  用法：
    powershell -ExecutionPolicy Bypass -File install-system-fonts.ps1
    powershell -ExecutionPolicy Bypass -File install-system-fonts.ps1 -Manifest ..\build\manifest.json
    powershell -ExecutionPolicy Bypass -File install-system-fonts.ps1 -DryRun

  回滚：restore-system-fonts.ps1，然后重启。
#>

[CmdletBinding()]
param(
    [string]$Manifest,
    [switch]$DryRun,
    [switch]$SkipRestorePoint,
    [switch]$Force
)

$ErrorActionPreference = 'Stop'

if (-not $Manifest) { $Manifest = Join-Path $PSScriptRoot '..\build\manifest.json' }

$fontDir  = Join-Path $env:WINDIR 'Fonts'
$psKey    = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Fonts'
$stateDir = Join-Path $env:LOCALAPPDATA 'WindowsFontSkill'
$logsDir  = Join-Path $stateDir 'logs'
if (-not $DryRun -and -not (Test-Path $logsDir)) { New-Item -ItemType Directory -Path $logsDir -Force | Out-Null }

$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
if (-not $DryRun) { Start-Transcript -Path (Join-Path $logsDir "install-$stamp.log") -Force | Out-Null }

function Write-Step([string]$text) { Write-Host ''; Write-Host "=== $text ===" }

$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
    [Security.Principal.WindowsBuiltInRole]::Administrator)

if (-not $isAdmin -and -not $DryRun) {
    Write-Host 'ERROR: 需要管理员权限。请右键“以管理员身份运行”，或在 UAC 提示中点“是”。'
    exit 2
}

$manifestPath = (Resolve-Path $Manifest -ErrorAction Stop).Path
$doc = Get-Content $manifestPath -Raw -Encoding UTF8 | ConvertFrom-Json
$buildDir = $doc.build_dir
if (-not (Test-Path $buildDir)) { $buildDir = Split-Path $manifestPath -Parent }

$entries = @()
foreach ($slot in $doc.slots) { $entries += $slot }
$entries += $doc.variable_slot

Write-Host "目标字体家族 : $($doc.target_family)"
Write-Host "构建目录     : $buildDir"
Write-Host "条目数       : $($entries.Count)"
Write-Host "DryRun       : $DryRun"

Write-Step '0) 检查是否已经安装过'
$already = $false
foreach ($e in $entries) {
    $cur = (Get-ItemProperty -Path $psKey -Name $e.reg -ErrorAction SilentlyContinue).($e.reg)
    if ($cur -and $cur -like '*_system_mod*') { $already = $true }
}
if ($already -and -not $Force -and -not $DryRun) {
    Write-Host '检测到注册表已指向伪装字体。若确实要重装，请加 -Force 参数。'
    Write-Host '（重复安装会用“已改过的值”覆盖备份，导致无法回到原始状态。）'
    exit 3
}

if (-not $SkipRestorePoint -and -not $DryRun) {
    Write-Step '1) 尝试创建系统还原点'
    try {
        Checkpoint-Computer -Description 'Before system font change' -RestorePointType 'MODIFY_SETTINGS' -ErrorAction Stop
        Write-Host '  已创建系统还原点'
    } catch {
        Write-Host "  跳过：$($_.Exception.Message)"
    }
}

Write-Step '2) 备份原始注册表值'
$values = [ordered]@{}
foreach ($e in $entries) {
    $cur = (Get-ItemProperty -Path $psKey -Name $e.reg -ErrorAction SilentlyContinue).($e.reg)
    $values[$e.reg] = $cur
    $shown = if ($cur) { $cur } else { '(不存在)' }
    Write-Host ('  {0,-34} = {1}' -f $e.reg, $shown)
}
$state = [ordered]@{
    created  = (Get-Date).ToString('o')
    manifest = $manifestPath
    values   = $values
    files    = @($entries | ForEach-Object { $_.file })
}
$statePath = Join-Path $logsDir 'original-values.json'
if (-not $DryRun) {
    $state | ConvertTo-Json -Depth 5 | Set-Content -Path $statePath -Encoding UTF8
    $regBackup = Join-Path $logsDir "HKLM-Fonts-$stamp.reg"
    & reg.exe export 'HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Fonts' $regBackup /y | Out-Null
    Write-Host "  状态已保存 $statePath"
    Write-Host "  注册表已导出 $regBackup"
} else {
    Write-Host "  [DryRun] 将写入 $statePath"
}

Write-Step '3) 复制字体文件到系统字体目录'
foreach ($e in $entries) {
    $src = Join-Path $buildDir $e.file
    if (-not (Test-Path $src)) { throw "缺少构建产物：$src" }
    $dst = Join-Path $fontDir $e.file
    if ($DryRun) {
        Write-Host "  [DryRun] 复制 $($e.file)"
    } else {
        Copy-Item -LiteralPath $src -Destination $dst -Force
        Write-Host "  已复制 $($e.file)"
    }
}

Write-Step '4) 重定向注册表'
foreach ($e in $entries) {
    if ($DryRun) {
        Write-Host ('  [DryRun] {0,-34} -> {1}' -f $e.reg, $e.file)
        continue
    }
    & reg.exe add 'HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Fonts' /v $e.reg /t REG_SZ /d $e.file /f | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "写注册表失败：$($e.reg)" }
    Write-Host ('  {0,-34} -> {1}' -f $e.reg, $e.file)
}

Write-Step '5) 校验'
foreach ($e in $entries) {
    if ($DryRun) { continue }
    $now = (Get-ItemProperty -Path $psKey -Name $e.reg).($e.reg)
    $exists = Test-Path (Join-Path $fontDir $e.file)
    Write-Host ('  {0,-34} = {1}  file={2}' -f $e.reg, $now, $exists)
}

Write-Host ''
Write-Host '完成。必须重启后才会生效（字体缓存在启动时重建）。'
Write-Host '回滚：管理员运行 restore-system-fonts.ps1，然后再重启。'
if (-not $DryRun) { Stop-Transcript | Out-Null }
