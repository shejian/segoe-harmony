# segoe-harmony

**把 Windows 的系统界面字体换成鸿蒙字体（HarmonyOS Sans）——包括 Win11 的任务栏、开始菜单、设置和 UWP 应用。**

机制是通用的，任何已安装的字体家族都能用；鸿蒙是这个项目实际开发和验证的对象，示例也以它为准。

[English](README.md) | 简体中文

Windows 没有提供改界面字体的正规途径，而常见的两种做法各有一半失效：注册表 `FontSubstitutes` 只对传统 Win32 程序有效；把字体文件盖到 `segoeui.ttf` 上则会被 Windows 资源保护还原，还会在更新时出问题。

这个项目的做法是第三条路：**让你的字体"冒充" Segoe UI**，再让字体注册表指向它。全程不修改任何系统字体文件，所以回滚只是把几个注册表值改回去。

## 原理

| 渲染路径 | 谁在用 | 认什么 |
| --- | --- | --- |
| GDI | 传统 Win32：菜单、对话框、MMC、安装程序 | `HKLM/HKCU\...\FontSubstitutes` |
| DirectWrite | Win11 外壳（任务栏、开始、设置）、UWP/WinUI | 系统字体集合（启动时按 `HKLM\...\Fonts` 建立） |

因此项目分两个阶段：

| 阶段 | 需要管理员 | 影响范围 | 需要重启 |
| --- | --- | --- | --- |
| 一、字体替换 | 否 | 传统 Win32 界面 | 否 |
| 二、系统伪装 | 是 | 以上全部 + 外壳 / UWP | 是 |

阶段二会重写字体六个字重的 `name` 表，让它们自称 `Segoe UI`、`Segoe UI Light` …… `Segoe UI Black`（nameID 16 统一，Windows 才会把它们归成一个家族），复制成 `C:\Windows\Fonts\*_system_mod.ttf`，然后把七个注册表值改指向新文件——六个静态字重，外加 `Segoe UI Variable` 槽位。

`Segoe UI Variable` 槽位放的是一份你字体 Regular 的原样副本。它内部家族名仍是你自己的字体，于是字体集合里 `Segoe UI Variable` 这个家族消失，外壳回退到 `Segoe UI`——而它已经被换成你的字体了。两条解析路径都落到同一套字形，这是刻意设计，也是外壳会跟着变的原因。

## 环境要求

- Windows 10 / 11
- Python 3.9+（仅用于生成伪装字体）
- 阶段二需要管理员权限
- 目标字体已安装（当前用户安装即可）

## 快速开始

```powershell
# 0. 看系统里有哪些字体家族和字重
python scripts/list-font-families.py --grep harmony

# 1. 准备 fontTools（不依赖 pip）
python scripts/bootstrap-fonttools.py

# 2. 生成伪装字体 + manifest.json
python scripts/build-fonts.py --family "HarmonyOS Sans SC" --out build

# 3. 先预览，再安装（会弹 UAC）
powershell -ExecutionPolicy Bypass -File scripts/install-system-fonts.ps1 -Manifest build\manifest.json -DryRun
powershell -ExecutionPolicy Bypass -File scripts/install-system-fonts.ps1 -Manifest build\manifest.json

# 4. 重启
# 5. 验证
powershell -ExecutionPolicy Bypass -File scripts/verify-fonts.ps1 -Manifest build\manifest.json
```

只做阶段一（不需要管理员、不用重启、只影响传统界面）：

```powershell
powershell -ExecutionPolicy Bypass -File scripts/stage1-font-substitutes.ps1 -Family "HarmonyOS Sans SC"
```

目标字体含中文字形、并且想把微软雅黑一起换掉时加 `-IncludeChinese`；纯拉丁字体**不要**加，否则中文会变方块。

## 验证

`verify-fonts.ps1` 会检查注册表指向、文件是否就位、GDI 能否加载，并用 `Segoe UI` 和目标家族分别渲染同一串文本比较宽度。重启后两者必须完全一致：

```
'Segoe UI'          width = 354
'HarmonyOS Sans SC' width = 354
=> 一致：替换已经生效。
```

## 回滚

```powershell
powershell -ExecutionPolicy Bypass -File scripts/restore-system-fonts.ps1
# 然后重启
```

阶段一用 `stage1-font-substitutes.ps1 -Undo` 撤销。

备份（原始值 JSON + `.reg` 导出）在 `%LOCALAPPDATA%\WindowsFontSkill\logs\`。万一界面异常到没法操作，同一个脚本可以在安全模式里运行，或用任务管理器 → 文件 → 运行新任务（勾选以管理员权限）执行。

## 作为 DSH 技能使用

本仓库同时是一个 [DeepSeek Harness](https://github.com/deepseek-ai) 技能：把整个文件夹放进 `%USERPROFILE%\.dsh\skills\`，然后直接对 agent 说「把系统字体换成 XX」或「恢复默认字体」。流程和硬性规则都在 `SKILL.md` 里。

## 已知限制

- 斜体（6 个文件）没有替换，斜体文字仍是原生 Segoe UI Italic。
- 目标字体缺字形的地方会显示方块，应用前先确认字形覆盖。
- 不同字体的度量（UPM、x-height）不同，个别界面元素可能轻微错位。
- Windows 功能更新可能重新登记系统字体，重跑安装脚本即可。
- 自带字体的第三方程序（浏览器、Office、VS Code 等）不会跟着变。

## 已验证环境

- Windows 11 Build 26220 + HarmonyOS Sans SC（六个字重）

## 目录结构

```
SKILL.md                      DSH 技能说明（给 agent 看）
README.md / README.zh-CN.md   英文 / 中文说明
scripts/
  list-font-families.py       列出已安装字体家族与字重
  bootstrap-fonttools.py      下载 fontTools 到 vendor/（绕开 pip）
  build-fonts.py              生成伪装字体 + manifest.json
  install-system-fonts.ps1    管理员安装（-DryRun / -Force）
  restore-system-fonts.ps1    管理员回滚
  stage1-font-substitutes.ps1 用户级替换 / -Undo
  verify-fonts.ps1            只读校验
references/
  how-it-works.md             GDI 与 DirectWrite、字体缓存、回退链
  troubleshooting.md          方块字、字重不对、外壳没变、故障恢复
  verification.md             验证清单
```

## 免责声明

- 与微软及任何字体厂商无关。
- 仓库不附带任何字体文件；所用字体的授权由使用者自行确认。
- 修改系统字体登记存在风险，请务必保留回滚路径。

## 许可证

[MIT](LICENSE)
