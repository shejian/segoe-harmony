# Contributing

Thanks for taking a look. This project touches system-level font registration, so a few rules matter more than usual.

## Before you open a PR

- Test on a real Windows machine. "It should work" is not enough for registry-level changes.
- Keep the rollback path intact: `install-system-fonts.ps1` must always leave `%LOCALAPPDATA%\WindowsFontSkill\logs\original-values.json` behind, and `restore-system-fonts.ps1` must always be able to consume it.
- Never write to `C:\Windows\Fonts\segoeui*.ttf` or `SegUIVar.ttf`. The whole design depends on leaving those files untouched.
- Do not commit `vendor/`, `build/`, zip files, or font files.

## PowerShell scripts

- Windows PowerShell 5.1 must be able to parse them, which means **UTF-8 with BOM** for files containing non-ASCII text. Saving without a BOM silently breaks every Chinese string.
- Keep `-DryRun` working for anything that mutates state.
- Prefer `reg.exe` over `Set-ItemProperty` for `HKLM` writes so the behaviour is identical across PowerShell versions.

## Python scripts

- Standard library plus fontTools only.
- `build-fonts.py` must stay idempotent: never treat a previously generated `*_system_mod.ttf` as a source font.

## Reporting issues

Please include:

- Windows build (`winver`)
- the font family and where it came from
- the output of `scripts/verify-fonts.ps1`
- whether the shell (taskbar / Start / Settings) or only classic apps failed to change
