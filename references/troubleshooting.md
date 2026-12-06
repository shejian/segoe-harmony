# 故障排查

## 界面出现方块 / 豆腐块

目标字体缺对应字形。检查：

```powershell
python -c "from fontTools.ttLib import TTFont; f=TTFont(r'字体文件.ttf'); cm=f.getBestCmap(); print('中文' if 0x4E2D in cm else '无中文', 'ASCII' if 0x41 in cm else '无ASCII')"
```

- 中文界面变方块：说明用了纯拉丁字体却加了 `-IncludeChinese`。去掉它，或换含 CJK 的字体（思源黑体、鸿蒙 SC、MiSans 等）。
- 个别符号变方块：目标字体缺少 `✓ ⌘ ⚙ ✗` 之类符号。GDI 会通过字体链接回退到 `Segoe UI Symbol`，通常不影响使用；若很在意，换字体。
- 整个界面全是方块：字体文件损坏，立即回滚（见文末）。

## 字重不对 / 全是一个粗细

`build-fonts.py` 会打印 `nearest available: <重量>`。目标家族如果没有 300/600/900，
脚本会退而用最接近的字重。想要更准确，用 `-regular` 手动指定各字重来源，或换一个
字重齐全的字体家族。

## 重启后任务栏 / 开始菜单还是老字体

1. 先确认真的重启过（字体缓存只在启动时重建）。
2. 跑 `verify-fonts.ps1`：如果"注册表指向"全是 OK 但度量仍不一致，说明外壳没走到预期回退路径。
   此时可以试着把 `SegUIVar_system_mod.ttf` 复制成一份内部家族名就叫 `Segoe UI Variable` 的字体再注册
   （修改 `build-fonts.py` 里 variable 槽位的处理），但这一步没有稳定保证，属于实验性。
3. 也可能是 Windows 更新后字体缓存重建把注册表重置了 —— 重跑 `install-system-fonts.ps1 -Force`。

## Windows 更新后被打回原形

功能更新会重新登记系统字体。重跑 `install-system-fonts.ps1 -Force` 即可；
注意 `-Force` 会用当前（可能已经是改过的）值覆盖备份，如果备份还在 `%LOCALAPPDATA%\WindowsFontSkill\logs\`，
先确认它记录的是原始值。

## 安装脚本报"检测到注册表已指向伪装字体"

说明装过了。真要重装用 `-Force`；不确定时先跑 `restore-system-fonts.ps1` 回到干净状态。

## 界面异常到没法正常操作（最坏情况）

回滚方式按可用程度排序：

1. 还能打开资源管理器/命令行：管理员运行
   `powershell -ExecutionPolicy Bypass -File scripts/restore-system-fonts.ps1`，然后重启。
2. 界面完全没法用：Ctrl+Alt+Del → 任务管理器 → 文件 → 运行新任务 → 勾选"以系统管理权限创建"
   → 运行上面的命令。
3. 进不去桌面：开机时进安全模式（设置 → 恢复 → 高级启动，或开机强制断电三次），
   在安全模式里跑同一个脚本；或者用另一个管理员账户登录后运行。
4. 最后手段：`regedit` 导入安装时导出的
   `%LOCALAPPDATA%\WindowsFontSkill\logs\HKLM-Fonts-*.reg`，再手动删除
   `C:\Windows\Fonts\*_system_mod.ttf`。

## UAC 不弹出 / 提权被拒

- 用 `Start-Process powershell -Verb RunAs -Wait`，并且确认当前会话是交互式桌面会话
  （`(Get-Process -Id $PID).SessionId` 不是 0）。
- 公司域策略可能禁止提权，这种情况下阶段二做不了，只能停在阶段一。

## 中文脚本报解析错误 / 乱码

Windows PowerShell 5.1 读无 BOM 的 UTF-8 中文脚本会按 ANSI 解码。
本目录的 `.ps1` 都带 BOM；如果你改过脚本，重新保存为 "UTF-8 with BOM"。

## Python 相关

- `fontTools is not available`：先跑 `python scripts/bootstrap-fonttools.py`。
- `pip install` 报 `Permission denied`：DSH 沙箱的临时目录限制，别用 pip，用上面的 bootstrap。
- `no installed font family matches`：家族名不对，跑 `list-font-families.py` 复制准确名字
  （注意中文字体和拉丁字体的家族名可能不一样）。
