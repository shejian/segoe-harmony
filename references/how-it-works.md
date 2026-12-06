# 原理：Windows 是怎么找到界面字体的

## 两条渲染路径

| 路径 | 谁在用 | 认什么 |
|---|---|---|
| GDI / GDI+ | 传统 Win32 程序：菜单、对话框、MMC、设备管理器、安装程序、大量国产软件 | `HKCU/HKLM\...\FontSubstitutes`、窗口度量里的 LOGFONT |
| DirectWrite | Win11 外壳（任务栏、开始、设置、通知）、UWP/WinUI、部分现代程序 | 系统字体集合（由字体缓存服务在启动时按 `HKLM\...\Fonts` 建立） |

这解释了两件事：

1. 只改 `FontSubstitutes`，传统程序会变，但任务栏、开始菜单纹丝不动 —— 因为 DirectWrite 根本不读它。
2. 只替换字体文件，注册表里旧值还指着老文件时，字体缓存仍然用旧的。

## 字体缓存与注册表的关系

`HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Fonts` 是"字体名 → 文件"的登记表，
值名形如 `Segoe UI (TrueType)`，数据是文件名（相对 `C:\Windows\Fonts`）。

启动时字体缓存服务（FontCache）读这张表，加载每个文件、读它内部的 name 表，构建
"家族名 → 文件"的映射，并缓存到 `FNTCACHE.DAT`。因此：

- 改注册表指向后，要等缓存重建（重启）才生效。
- 家族名最终来自**字体文件内部的 name 表**，注册表值名只是登记用的标签。

## 伪装（impersonation）的做法

`build-fonts.py` 拿目标字体的六个字重，逐个重写 name 表：

| nameID | 含义 | 改成 |
|---|---|---|
| 1 | 家族名 | `Segoe UI`（Light/Semilight/Semibold/Black 用 `Segoe UI Light` 这类独立家族名） |
| 2 | 子家族 | `Regular` / `Bold` |
| 3 | 唯一标识 | 任意唯一串 |
| 4 | 全名 | `Segoe UI Light` 等 |
| 6 | PostScript 名 | `SegoeUI-Light` 等 |
| 16 | 排版家族名 | 统一 `Segoe UI`（系统据此把六个字重归为一个家族） |
| 17 | 排版子家族 | `Light` / `Semilight` / `Regular` / `Semibold` / `Bold` / `Black` |

再把 `OS/2.usWeightClass` 设成对应字重（300/350/400/600/700/900），清掉 italic 位、
按需设置 bold 位。字形、cmap、字距全部保留目标字体原样。

生成的文件叫 `*_system_mod.ttf`，注册表里原来那 7 个值改指向它们。**原始
`segoeui*.ttf` 一个字节都没动**，所以回滚只是把注册表改回去。

## 为什么要占 `Segoe UI Variable` 这个槽

Win11 外壳请求的家族名是 `Segoe UI Variable`（及其 Text/Display/Small 实例）。
如果它还在，外壳就不会回退到 `Segoe UI`，替换静态字重对外壳无效。

脚本把 `Segoe UI Variable (TrueType)` 指向一份目标字体 Regular 的副本。这样无论系统：

- 按注册表值名解析 → 直接用这份副本（鸿蒙/目标字形）；
- 按字体内部家族名解析 → 找不到 `Segoe UI Variable`，回退到默认 UI 字体 `Segoe UI` → 已被替换成目标字体。

两条路都落到目标字体。这是故意留的"双保险"。

## 为什么不直接覆盖系统字体文件

`C:\Windows\Fonts\segoeui*.ttf` 受 Windows 资源保护（WRP），所有者是 TrustedInstaller：

- 要 `takeown` + `icacls` 才能改，改完 SFC 会报错、功能更新会覆盖回去；
- 改坏了很难在无界面环境下恢复。

改注册表指向是同一效果的"软"做法，可秒回滚，也不需要动受保护文件。

## 度量差异

不同字体 upem 不同（Segoe UI 2048，HarmonyOS Sans SC 1000），但系统按 em 缩放，
所以像素高度基本一致；差异主要在 x-height、字宽和行高，可能让个别界面元素轻微错位。
`references/verification.md` 的度量对比就是用来量化这个差异的。
