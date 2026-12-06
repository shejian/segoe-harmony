<#
  verify-fonts.ps1 —— 检查字体替换是否已正确落地（只读，不需要管理员）
  用法：
    powershell -ExecutionPolicy Bypass -File verify-fonts.ps1
    powershell -ExecutionPolicy Bypass -File verify-fonts.ps1 -Manifest ..\build\manifest.json
#>

[CmdletBinding()]
param(
    [string]$Manifest
)

$ErrorActionPreference = 'Stop'
if (-not $Manifest) { $Manifest = Join-Path $PSScriptRoot '..\build\manifest.json' }
$psKey   = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Fonts'
$fontDir = Join-Path $env:WINDIR 'Fonts'

if (-not (Test-Path $Manifest)) {
    Write-Host "找不到 manifest：$Manifest"
    exit 2
}
$doc = Get-Content $Manifest -Raw -Encoding UTF8 | ConvertFrom-Json
$entries = @($doc.slots) + @($doc.variable_slot)

Write-Host "目标家族：$($doc.target_family)"
Write-Host ''
Write-Host '--- 1) 注册表指向 ---'
$ok = $true
foreach ($e in $entries) {
    $now = (Get-ItemProperty -Path $psKey -Name $e.reg -ErrorAction SilentlyContinue).($e.reg)
    $good = ($now -eq $e.file)
    if (-not $good) { $ok = $false }
    Write-Host ('  [{0}] {1,-34} = {2}' -f $(if ($good) { 'OK' } else { '!!' }), $e.reg, $(if ($now) { $now } else { '(缺失)' }))
}

Write-Host ''
Write-Host '--- 2) 文件存在性 ---'
foreach ($e in $entries) {
    $p = Join-Path $fontDir $e.file
    $exists = Test-Path $p
    $size = if ($exists) { (Get-Item $p).Length } else { 0 }
    if (-not $exists) { $ok = $false }
    Write-Host ('  [{0}] {1,-26} {2,10:N0} bytes' -f $(if ($exists) { 'OK' } else { '!!' }), $e.file, $size)
}

Write-Host ''
Write-Host '--- 3) Windows 能否加载这些字体 ---'
$src = @'
using System;
using System.Runtime.InteropServices;
public class FontProbe {
  [DllImport("gdi32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
  public static extern int AddFontResourceEx(string path, uint fl, IntPtr res);
  [DllImport("gdi32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
  public static extern bool RemoveFontResourceEx(string path, uint fl, IntPtr res);
}
'@
Add-Type -TypeDefinition $src -Language CSharp
foreach ($e in $entries) {
    $p = Join-Path $fontDir $e.file
    if (-not (Test-Path $p)) { Write-Host "  [!!] $($e.file) 不存在"; $ok = $false; continue }
    $added = [FontProbe]::AddFontResourceEx($p, 0x10, [IntPtr]::Zero)
    if ($added -gt 0) {
        [FontProbe]::RemoveFontResourceEx($p, 0x10, [IntPtr]::Zero) | Out-Null
        Write-Host "  [OK] $($e.file) 可被 GDI 加载"
    } else {
        Write-Host "  [!!] $($e.file) 加载失败（字体可能损坏）"
        $ok = $false
    }
}

Write-Host ''
Write-Host '--- 4) GDI 实际映射度量（重启后应显示两者一致）---'
$src2 = @'
using System;
using System.Runtime.InteropServices;
using System.Text;
public class MetricProbe {
  [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Unicode)]
  public struct LOGFONT {
    public int lfHeight; public int lfWidth; public int lfEscapement; public int lfOrientation;
    public int lfWeight; public byte lfItalic; public byte lfUnderline; public byte lfStrikeOut;
    public byte lfCharSet; public byte lfOutPrecision; public byte lfClipPrecision; public byte lfQuality;
    public byte lfPitchAndFamily;
    [MarshalAs(UnmanagedType.ByValTStr, SizeConst=32)] public string lfFaceName;
  }
  [StructLayout(LayoutKind.Sequential)] public struct SIZE { public int cx; public int cy; }
  [DllImport("gdi32.dll", CharSet=CharSet.Unicode)] public static extern IntPtr CreateFontIndirect(ref LOGFONT lf);
  [DllImport("gdi32.dll")] public static extern IntPtr CreateCompatibleDC(IntPtr hdc);
  [DllImport("gdi32.dll")] public static extern IntPtr SelectObject(IntPtr hdc, IntPtr obj);
  [DllImport("gdi32.dll", CharSet=CharSet.Unicode)] public static extern bool GetTextExtentPoint32(IntPtr hdc, string s, int c, out SIZE sz);
  [DllImport("gdi32.dll")] public static extern bool DeleteObject(IntPtr obj);
  [DllImport("gdi32.dll")] public static extern bool DeleteDC(IntPtr hdc);
  public static int Measure(string face, string text) {
    LOGFONT lf = new LOGFONT();
    lf.lfHeight = -24; lf.lfWeight = 400; lf.lfCharSet = 1; lf.lfFaceName = face;
    IntPtr hf = CreateFontIndirect(ref lf);
    IntPtr dc = CreateCompatibleDC(IntPtr.Zero);
    IntPtr old = SelectObject(dc, hf);
    SIZE sz; GetTextExtentPoint32(dc, text, text.Length, out sz);
    SelectObject(dc, old); DeleteObject(hf); DeleteDC(dc);
    return sz.cx;
  }
}
'@
Add-Type -TypeDefinition $src2 -Language CSharp
$sample = 'Hamburgefonstiv 字体测试 Wide'
$seg = [MetricProbe]::Measure('Segoe UI', $sample)
$tgt = [MetricProbe]::Measure($doc.target_family, $sample)
Write-Host ("  'Segoe UI'          width = {0}" -f $seg)
Write-Host ("  '{0}' width = {1}" -f $doc.target_family, $tgt)
if ($seg -eq $tgt) {
    Write-Host '  => 一致：替换已经生效。'
} else {
    Write-Host '  => 不一致：如果刚安装还没重启，这是正常现象；重启后再跑一次。'
}

Write-Host ''
if ($ok) { Write-Host '结论：注册表与文件层面都已就绪，重启后生效。' } else { Write-Host '结论：存在未就绪项，见上面的 [!!]。' }
