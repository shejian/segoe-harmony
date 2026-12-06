#!/usr/bin/env python3
"""List installed Windows font families with their available weights.

    python scripts/list-font-families.py
    python scripts/list-font-families.py --grep harmony

Reads HKLM and HKCU font registrations, so per-user fonts (installed without
admin) show up too.
"""

import argparse
import os
import sys

try:
    from fontTools.ttLib import TTFont
except ImportError:
    _vendor = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'vendor'))
    if os.path.isdir(_vendor):
        sys.path.insert(0, _vendor)
    try:
        from fontTools.ttLib import TTFont
    except ImportError:
        sys.exit('ERROR: fontTools is not available. Run: python scripts/bootstrap-fonttools.py')

import winreg

WINDIR = os.environ.get('WINDIR', r'C:\Windows')
FONTS_DIR = os.path.join(WINDIR, 'Fonts')


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--grep', default='', help='only show families matching this substring (case-insensitive)')
    args = ap.parse_args()

    families = {}
    for hive, sub in (
        (winreg.HKEY_LOCAL_MACHINE, r'SOFTWARE\Microsoft\Windows NT\CurrentVersion\Fonts'),
        (winreg.HKEY_CURRENT_USER, r'SOFTWARE\Microsoft\Windows NT\CurrentVersion\Fonts'),
    ):
        try:
            key = winreg.OpenKey(hive, sub)
        except OSError:
            continue
        with key:
            i = 0
            while True:
                try:
                    _, value, _ = winreg.EnumValue(key, i)
                except OSError:
                    break
                i += 1
                if not isinstance(value, str) or not value.lower().endswith(('.ttf', '.otf')):
                    continue
                path = value if os.path.isabs(value) else os.path.join(FONTS_DIR, value)
                if not os.path.exists(path):
                    continue
                try:
                    font = TTFont(path, lazy=True)
                    names = {rec.nameID: rec.toUnicode() for rec in font['name'].names
                             if rec.nameID in (1, 16) and rec.platformID == 3}
                    weight = font['OS/2'].usWeightClass if 'OS/2' in font else 400
                    font.close()
                except Exception:
                    continue
                family = names.get(16) or names.get(1)
                if not family:
                    continue
                families.setdefault(family, []).append((weight, os.path.basename(path)))

    needle = args.grep.lower()
    shown = 0
    for family in sorted(families, key=str.lower):
        if needle and needle not in family.lower():
            continue
        weights = sorted({w for w, _ in families[family]})
        print('%-40s weights=%-28s files=%s' % (
            family,
            ','.join(str(w) for w in weights),
            ', '.join(sorted({f for _, f in families[family]})[:3])))
        shown += 1
    print('\n%d families listed.' % shown)


if __name__ == '__main__':
    main()
