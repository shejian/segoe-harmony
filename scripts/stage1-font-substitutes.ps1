<#
  stage1-font-substitutes.ps1 —— 不需要管理员权限（只写当前用户 HKCU）
  第一阶段：把传统 Win32 界面（菜单、对话框、MMC、安装程序等）的字体重定向到目标字体。
  只影响 GDI 程序；Win11 外壳（任务栏/开始/设置）需要第二阶段。

  用法：
    powershell -ExecutionPolicy Bypass -File stage1-font-substitutes.ps1 -Family "HarmonyOS Sans SC"
    powershell -ExecutionPolicy Bypass -File stage1-font-substitutes.ps1 -Family "..." -IncludeChinese
    powershell -ExecutionPolicy Bypass -File stage1-font-substitutes.ps1 -Undo
#>

[CmdletBinding()]
param(
    [string]$Family,
    [switch]$IncludeChinese,
    [switch]$Undo,
    [switch]$DryRun
)

$ErrorActionPreference = 'Stop'

$subKey   = 'HKCU:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\FontSubstitutes'
$stateDir = Join-Path $env:LOCALAPPDATA 'WindowsFontSkill'
$logsDir  = Join-Path $stateDir 'logs'
if (-not $DryRun -and -not (Test-Path $logsDir)) { New-Item -ItemType Directory -Path $logsDir -Force | Out-Null }
$statePath = Join-Path $logsDir 'substitutes-latest.json'

if ($Undo) {
    if (-not (Test-Path $statePath)) {
        Write-Host "没有找到 $statePath，无法撤销（可能从未执行过第一阶段）。"
        exit 0
    }
    $state = Get-Content $statePath -Raw -Encoding UTF8 | ConvertFrom-Json
    foreach ($name in $state.names) {
        if ($DryRun) { Write-Host "  [DryRun] 删除 $name"; continue }
        if ((Get-Item $subKey -ErrorAction SilentlyContinue) -and ((Get-Item $subKey).GetValueNames() -contains $name)) {
            Remove-ItemProperty -Path $subKey -Name $name -Force
            Write-Host "  已删除 $name"
        }
    }
    if (-not $DryRun) { Remove-Item $statePath -Force }
    Write-Host '第一阶段已撤销。注销或重启后恢复。'
    exit 0
}

if (-not $Family) {
    Write-Host 'ERROR: 需要 -Family "字体家族名"（可先用 list-font-families.py 查询）。'
    exit 2
}

$map = [ordered]@{
    'Segoe UI'                  = $Family
    'Segoe UI Semibold'         = $Family
    'Segoe UI Light'            = $Family
    'Segoe UI Variable'         = $Family
    'Segoe UI Variable Text'    = $Family
    'Segoe UI Variable Display' = $Family
    'Segoe UI Variable Small'   = $Family
}
if ($IncludeChinese) {
    $map['Microsoft YaHei']        = $Family
    $map['Microsoft YaHei UI']     = $Family
    $map['Microsoft YaHei Light']  = $Family
    $map['Microsoft YaHei UI Light'] = $Family
    $map['微软雅黑']                = $Family
    $map['微软雅黑 Light']          = $Family
}

Write-Host "目标家族：$Family"
if ($IncludeChinese) { Write-Host '已包含中文界面字体（微软雅黑）替换；请确认目标字体含中文字形。' }

if (-not (Test-Path $subKey)) {
    if ($DryRun) { Write-Host "  [DryRun] 创建 $subKey" } else { New-Item -Path $subKey -Force | Out-Null }
}

$names = @()
foreach ($name in $map.Keys) {
    $value = $map[$name]
    if ($DryRun) {
        Write-Host ('  [DryRun] {0,-28} -> {1}' -f $name, $value)
        continue
    }
    New-ItemProperty -Path $subKey -Name $name -Value $value -PropertyType String -Force | Out-Null
    Write-Host ('  {0,-28} -> {1}' -f $name, $value)
    $names += $name
}

if (-not $DryRun) {
    [ordered]@{ created = (Get-Date).ToString('o'); family = $Family; names = $names } |
        ConvertTo-Json -Depth 4 | Set-Content -Path $statePath -Encoding UTF8
    Write-Host ''
    Write-Host "状态已保存 $statePath"
    Write-Host '新开的 GDI 程序立即生效；已打开的窗口需重开。'
    Write-Host '撤销：加 -Undo 再运行一次。'
}
