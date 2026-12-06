# 验证方法

## 1. 装机后、重启前

```powershell
powershell -ExecutionPolicy Bypass -File scripts/verify-fonts.ps1 -Manifest build\manifest.json
```

应该看到：

- 7 个注册表值全部 `[OK]`，指向 `*_system_mod.ttf`
- 7 个文件都在 `C:\Windows\Fonts`，大小正常（CJK 字体通常几 MB）
- 每个文件 `可被 GDI 加载`
- 度量对比**此时通常不一致**——字体缓存还没重建，属正常

## 2. 重启后

再跑一次同样的命令。度量一节应该变成：

```
'Segoe UI'          width = 354
'目标字体'           width = 354
=> 一致：替换已经生效。
```

原理：让 GDI 分别用 `Segoe UI` 和目标家族渲染同一串文本，量出的宽度相同，
说明 `Segoe UI` 这个名字背后已经是目标字体的字形。

也可以手工查：

```powershell
Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Fonts' |
  Select-Object 'Segoe UI (TrueType)','Segoe UI Variable (TrueType)'
```

## 3. 视觉检查清单

- 任务栏时钟、开始菜单、设置页标题
- Win+R 运行框
- 控制面板、设备管理器、注册表编辑器
- 新建一个记事本窗口（Win11 记事本是 WinUI，走 DirectWrite）
- 打开一个安装程序（走 GDI）
- 右键菜单

逐项确认字形确实变了（看 `a`、`g`、`l`、`1` 这些特征字母最明显）。

## 4. 阶段一（只改了 FontSubstitutes）的验证

不需要重启。新开一个 GDI 程序看菜单/对话框即可；已开的窗口要重开。
`verify-fonts.ps1` 的度量对比同样适用：只要 `Segoe UI` 与目标家族宽度一致就说明生效。

## 5. 回滚后的验证

跑完 `restore-system-fonts.ps1` 并重启后：

- `verify-fonts.ps1` 第 1、2 节应该报 `[!!]`（因为注册表已经不指向伪装文件了，这是预期的）
- 界面回到 Segoe UI

## 关于 `✓ ⌘ ⚙` 这类符号

`verify-fonts.ps1` 不做字形覆盖检查。需要时用：

```powershell
python -c "from fontTools.ttLib import TTFont; cm=TTFont(r'字体.ttf').getBestCmap(); print({c: (ord(c) in cm) for c in '✓⌘⚙中文A'})"
```
