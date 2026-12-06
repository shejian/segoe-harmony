# segoe-harmony

**Replace the Windows UI font with HarmonyOS Sans — including the Windows 11 taskbar, Start menu, Settings and UWP apps.**

The mechanism is generic: any installed font family works. HarmonyOS Sans is the case this project was built and verified for, and the one the examples use.

English | [简体中文](README.zh-CN.md)

Windows gives you no supported way to change the UI font, and the two obvious tricks each fail on half the system: registry `FontSubstitutes` only affects classic Win32 apps, while dropping a font file over `segoeui.ttf` gets reverted by Windows Resource Protection and breaks with updates.

This project takes a third route: **make your font impersonate Segoe UI**, then point the font registry at it. No system font file is ever modified, so rolling back is just restoring a few registry values.

## How it works

| Rendering path | Who uses it | What it reads |
| --- | --- | --- |
| GDI | Classic Win32: menus, dialogs, MMC, installers | `HKLM/HKCU\...\FontSubstitutes` |
| DirectWrite | Win11 shell (taskbar, Start, Settings), UWP/WinUI | the system font collection, built from `HKLM\...\Fonts` at boot |

So the project works in two stages:

| Stage | Admin | Affects | Reboot |
| --- | --- | --- | --- |
| 1. Font substitutes | no | classic Win32 UI | no |
| 2. System impersonation | yes | everything above + shell/UWP | yes |

Stage 2 rewrites the `name` table of six weights of your font so they claim to be `Segoe UI`, `Segoe UI Light`, …, `Segoe UI Black` (nameID 16 unified so Windows groups them as one family), copies them to `C:\Windows\Fonts\*_system_mod.ttf`, and repoints the seven registry values — six static weights plus the `Segoe UI Variable` slot.

The `Segoe UI Variable` slot receives a plain copy of your font's Regular weight. Its internal family name stays yours, so the family `Segoe UI Variable` disappears from the font collection and the shell falls back to `Segoe UI` — which is now your font. Both resolution paths end at the same glyphs. This is deliberate, and it is why the shell changes at all.

## Requirements

- Windows 10 or 11
- Python 3.9+ (only to build the patched fonts)
- Administrator rights for stage 2
- The font you want, installed (per-user is fine)

## Quick start

```powershell
# 0. See which families and weights are installed
python scripts/list-font-families.py --grep harmony

# 1. Vendor fontTools without pip (pip often fails under restricted environments)
python scripts/bootstrap-fonttools.py

# 2. Build impersonation fonts + manifest.json
python scripts/build-fonts.py --family "HarmonyOS Sans SC" --out build

# 3. Preview, then install (prompts for UAC)
powershell -ExecutionPolicy Bypass -File scripts/install-system-fonts.ps1 -Manifest build\manifest.json -DryRun
powershell -ExecutionPolicy Bypass -File scripts/install-system-fonts.ps1 -Manifest build\manifest.json

# 4. Reboot
# 5. Verify
powershell -ExecutionPolicy Bypass -File scripts/verify-fonts.ps1 -Manifest build\manifest.json
```

Stage 1 only (no admin, no reboot, classic UI only):

```powershell
powershell -ExecutionPolicy Bypass -File scripts/stage1-font-substitutes.ps1 -Family "HarmonyOS Sans SC"
```

Add `-IncludeChinese` if the target font contains CJK glyphs and you also want to remap `Microsoft YaHei` / `微软雅黑`. Do **not** add it for a Latin-only font.

## Verify

`verify-fonts.ps1` checks the registry pointers, the files, and whether GDI can load them. It also renders a sample string with both `Segoe UI` and your family and compares the measured width — after a reboot they must be identical:

```
'Segoe UI'          width = 354
'HarmonyOS Sans SC' width = 354
=> match: the replacement is active.
```

## Rollback

```powershell
powershell -ExecutionPolicy Bypass -File scripts/restore-system-fonts.ps1
# then reboot
```

Stage 1: `stage1-font-substitutes.ps1 -Undo`.

State and a `.reg` export are kept in `%LOCALAPPDATA%\WindowsFontSkill\logs\`. If the UI ever becomes unusable, the same script works from Safe Mode or from Task Manager → Run new task with administrator rights.

## Using it as a DSH skill

The repository is also a [DeepSeek Harness](https://github.com/deepseek-ai) skill: drop the folder into `%USERPROFILE%\.dsh\skills\` and ask the agent to change (or restore) the system font. `SKILL.md` contains the workflow and the hard rules.

## Known limitations

- Italic faces (6 files) are not replaced; italic text keeps the original Segoe UI Italic.
- A target font missing glyphs produces boxes. Check coverage before applying.
- Different metrics (UPM, x-height) can make a few UI elements look slightly off.
- Windows feature updates may re-register the system fonts; rerun the installer.
- Some third-party apps ship their own fonts and will not change.

## Tested on

- Windows 11 Build 26220 with HarmonyOS Sans SC (six weights)

## Repository layout

```
SKILL.md                      DSH skill instructions (agent-facing)
README.md / README.zh-CN.md   this file / Chinese version
scripts/
  list-font-families.py       list installed families and weights
  bootstrap-fonttools.py      vendor fontTools without pip
  build-fonts.py              build impersonation fonts + manifest
  install-system-fonts.ps1    admin install (-DryRun / -Force)
  restore-system-fonts.ps1    admin rollback
  stage1-font-substitutes.ps1 per-user substitutes / -Undo
  verify-fonts.ps1            read-only verification
references/
  how-it-works.md             GDI vs DirectWrite, font cache, fallback chain
  troubleshooting.md          boxes, wrong weights, shell unchanged, recovery
  verification.md             verification checklist
```

## Disclaimer

- Not affiliated with Microsoft or any font vendor.
- No font files are included. You are responsible for the license of the font you install.
- Modifying system font registration is done at your own risk; keep the rollback path in mind.

## License

[MIT](LICENSE)
