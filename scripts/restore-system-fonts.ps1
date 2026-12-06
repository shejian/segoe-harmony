<#
  restore-system-fonts.ps1 —— 必须以管理员身份运行
  撤销 install-system-fonts.ps1：
    1. 按 logs\original-values.json 恢复 HKLM Fonts 的原始指向；
    2. 删除伪装字体文件。
  完成后重启，即回到系统原生 Segoe UI。

  用法：
    powershell -ExecutionPolicy Bypass -File restore-system-fonts.ps1
    powershell -ExecutionPolicy Bypass -File restore-system-fonts.ps1 -DryRun
#>

[CmdletBinding()]
param(
    [switch]$DryRun
)

$ErrorActionPreference = 'Stop'

$fontDir  = Join-Path $env:WINDIR 'Fonts'
$psKey    = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Fonts'
$logsDir  = Join-Path (Join-Path $env:LOCALAPPDATA 'WindowsFontSkill') 'logs'
$statePath = Join-Path $logsDir 'original-values.json'
if (-not $DryRun -and -not (Test-Path $logsDir)) { New-Item -ItemType Directory -Path $logsDir -Force | Out-Null }

$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
if (-not $DryRun) { Start-Transcript -Path (Join-Path $logsDir "restore-$stamp.log") -Force | Out-Null }

$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
    [Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin -and -not $DryRun) {
    Write-Host 'ERROR: 需要管理员权限。请右键“以管理员身份运行”，或在 UAC 提示中点“是”。'
    exit 2
}

if (-not (Test-Path $statePath)) {
    Write-Host "ERROR: 找不到备份 $statePath。"
    Write-Host "如果安装时导出过 logs\HKLM-Fonts-*.reg，可以手动双击导入来恢复注册表。"
    if (-not $DryRun) { Stop-Transcript | Out-Null }
    exit 3
}

$state = Get-Content $statePath -Raw -Encoding UTF8 | ConvertFrom-Json

Write-Host '=== 1) 恢复注册表原始指向 ==='
foreach ($prop in $state.values.PSObject.Properties) {
    $name = $prop.Name
    $old  = $prop.Value
    if ($DryRun) {
        Write-Host ('  [DryRun] {0,-34} -> {1}' -f $name, $(if ($old) { $old } else { '(删除该值)' }))
        continue
    }
    if ($old) {
        & reg.exe add 'HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Fonts' /v $name /t REG_SZ /d $old /f | Out-Null
        Write-Host ('  {0,-34} -> {1}' -f $name, $old)
    } else {
        & reg.exe delete 'HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Fonts' /v $name /f 2>$null | Out-Null
        Write-Host ('  {0,-34} 已删除（原本不存在）' -f $name)
    }
}

Write-Host ''
Write-Host '=== 2) 删除伪装字体文件 ==='
foreach ($file in $state.files) {
    $p = Join-Path $fontDir $file
    if (-not (Test-Path $p)) { continue }
    if ($DryRun) {
        Write-Host "  [DryRun] 删除 $file"
        continue
    }
    try {
        Remove-Item -LiteralPath $p -Force
        Write-Host "  已删除 $file"
    } catch {
        Write-Host "  [!] 暂时无法删除 $file（被字体缓存占用，重启后可删）：$($_.Exception.Message)"
    }
}

Write-Host ''
Write-Host '完成。重启后恢复系统默认字体。'
if (-not $DryRun) { Stop-Transcript | Out-Null }
