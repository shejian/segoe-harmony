---
name: windows-system-font
description: 把 Windows 系统字体（含 Win11 任务栏、开始菜单、设置、UWP 应用）换成任意已安装字体，或撤销该改动。分两阶段：HKCU 字体替换（无需管理员，只影响传统 Win32 界面）与系统级 Segoe UI 伪装（需管理员 + 重启，覆盖外壳）。Use when the user wants to change or restore the Windows system/UI font.
---

# Windows 系统字体替换

把 Windows 的界面字体换成用户已安装的任意字体家族。核心思路是让目标字体"冒充" Segoe UI：
生成内部名字叫 `Segoe UI` 的新字体文件，再让注册表指向它们，**从不覆盖系统自带的字体文件**。

## 硬性规则

- **先问清楚两件事**：目标字体家族名；只做传统界面（阶段一）还是连任务栏/开始菜单一起做（阶段二，需要管理员 + 重启）。
- **没有备份不动手**：安装脚本自己会导出注册表并记录原值，不要绕过它手工写注册表。
- **永远不要**覆盖 `C:\Windows\Fonts\segoeui*.ttf` 或 `SegUIVar.ttf` 本体 —— 那是 Windows 资源保护（WRP）管辖的文件，改了既难回滚也会被更新打回。
- 阶段二**必须重启**才生效，并明确告知用户：重启会中断当前会话。
- 动手前提醒风险：字体缺字形会出现方块、某些界面文字可能错位、Windows 功能更新可能重置。
- 做完要告诉用户回滚方法（`restore-system-fonts.ps1`），并确认对方知道"界面异常时先回滚"。

## 工作流

### 0. 确认目标

```powershell
python scripts/list-font-families.py --grep <关键词>
```

列出已安装家族和字重。若目标字体没装，先让用户安装（双击字体文件 → 安装，或复制到 `%LOCALAPPDATA%\Microsoft\Windows\Fonts` 后注册）。

### 1. 阶段一：传统 Win32 界面（可选，无需管理员）

```powershell
powershell -ExecutionPolicy Bypass -File scripts/stage1-font-substitutes.ps1 -Family "字体家族名"
```

写 `HKCU\...\FontSubstitutes`，只影响 GDI 程序（菜单、对话框、MMC、安装程序）。
目标字体若含中文字形，加 `-IncludeChinese` 把微软雅黑也映射过去；纯拉丁字体不要加，否则中文变方块。
撤销：同一脚本加 `-Undo`。

### 2. 阶段二：系统外壳（需要管理员 + 重启）

```powershell
# 2a. 准备 fontTools（pip 在 DSH 沙箱里常失败，用这个脚本下载 wheel 解压到 vendor\）
python scripts/bootstrap-fonttools.py

# 2b. 生成伪装字体到 build\，并写出 build\manifest.json
python scripts/build-fonts.py --family "字体家族名" --out build

# 2c. 安装（会弹 UAC；先 DryRun 预览一遍更稳）
powershell -ExecutionPolicy Bypass -File scripts/install-system-fonts.ps1 -Manifest build\manifest.json -DryRun
powershell -ExecutionPolicy Bypass -File scripts/install-system-fonts.ps1 -Manifest build\manifest.json
```

`install-system-fonts.ps1` 会：备份 HKLM Fonts 到 `%LOCALAPPDATA%\WindowsFontSkill\logs\`、复制
`*_system_mod.ttf` 到 `C:\Windows\Fonts`、把 7 个注册表值（6 个静态字重 + `Segoe UI Variable`）指向新文件。

### 3. 校验

```powershell
powershell -ExecutionPolicy Bypass -File scripts/verify-fonts.ps1 -Manifest build\manifest.json
```

重启前：注册表/文件/GDI 加载检查都应通过；度量对比此时通常还不一致，属正常。
重启后：度量一致即替换生效。

### 4. 重启与确认

让用户重启，然后确认任务栏、开始菜单、设置页、Win+R 运行框都变成了目标字体。
若外壳仍没变，读 `references/troubleshooting.md`。

### 5. 回滚

```powershell
powershell -ExecutionPolicy Bypass -File scripts/restore-system-fonts.ps1
```

恢复原始注册表指向并删除伪装字体，然后重启。

## 环境注意事项（DSH 特有）

- DSH 的命令沙箱是 Low 完整性令牌：写 HKCU/HKLM 会被拒。需要时用 `sandbox_permissions: danger-full-access` 重试同一条命令并说明理由。
- 需要管理员时会弹 UAC。用 `Start-Process powershell -Verb RunAs -Wait` 启动脚本，用户点"是"后即可；不要假设进程本身已提权。
- 本目录的 `.ps1` 都带 UTF-8 BOM —— Windows PowerShell 5.1 读无 BOM 的中文脚本会乱码报错，改脚本后要保持 BOM。
- 沙箱里 `pip install` 常因临时目录权限失败；`bootstrap-fonttools.py` 用 urllib 直接下 wheel，绕开 pip。

## 文件

| 文件 | 用途 |
|---|---|
| `scripts/list-font-families.py` | 列已安装字体家族、字重 |
| `scripts/bootstrap-fonttools.py` | 把 fontTools 装进 `vendor\`（不依赖 pip） |
| `scripts/build-fonts.py` | 生成 6 个字重 + `Segoe UI Variable` 槽位的伪装字体，写 `manifest.json` |
| `scripts/install-system-fonts.ps1` | 管理员：复制 + 改注册表（支持 `-DryRun`） |
| `scripts/restore-system-fonts.ps1` | 管理员：恢复原值 + 删文件 |
| `scripts/stage1-font-substitutes.ps1` | 用户级 HKCU 替换 / `-Undo` |
| `scripts/verify-fonts.ps1` | 只读校验 |
| `references/how-it-works.md` | 原理：GDI vs DirectWrite、字体缓存、伪装与回退链 |
| `references/troubleshooting.md` | 常见故障：方块字、字重不对、外壳没变、更新打回、进不去桌面 |
| `references/verification.md` | 验证方法与重启前后检查清单 |
| `README.md` | 给人类看的说明（可直接转发给朋友） |
