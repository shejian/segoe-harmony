#!/usr/bin/env python3
"""Build fonts that impersonate the Segoe UI family from an installed font.

The generated files are *new* font files (``*_system_mod.ttf``) whose internal
name tables claim to be Segoe UI / Segoe UI Light / ... They are meant to be
registered in ``HKLM\\SOFTWARE\\Microsoft\\Windows NT\\CurrentVersion\\Fonts``
in place of the original Segoe UI entries, so Windows' font cache resolves
"Segoe UI" to these glyphs. Original system font files are never modified.

Usage:
    python build-fonts.py --family "HarmonyOS Sans SC" --out ../build
    python build-fonts.py --regular C:\\path\\Regular.ttf --out ../build
"""

import argparse
import difflib
import json
import os
import shutil
import sys
import time

try:
    from fontTools.ttLib import TTFont
    from fontTools.ttLib.tables._n_a_m_e import NameRecord
except ImportError:
    _vendor = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'vendor'))
    if os.path.isdir(_vendor):
        sys.path.insert(0, _vendor)
    try:
        from fontTools.ttLib import TTFont
        from fontTools.ttLib.tables._n_a_m_e import NameRecord
    except ImportError:
        sys.exit('ERROR: fontTools is not available. Run: python scripts/bootstrap-fonttools.py')

WINDIR = os.environ.get('WINDIR', r'C:\Windows')
FONTS_DIR = os.path.join(WINDIR, 'Fonts')
FONT_EXTS = ('.ttf', '.otf')

# reg_value, output_name, nid1, nid2, nid4, nid6, nid16, nid17, weight
SLOTS = [
    ('Segoe UI (TrueType)',           'segoeui_system_mod.ttf',   'Segoe UI',           'Regular',   'Segoe UI',           'SegoeUI',           'Segoe UI', 'Regular',   400),
    ('Segoe UI Light (TrueType)',     'segoeuil_system_mod.ttf',  'Segoe UI Light',     'Regular',   'Segoe UI Light',     'SegoeUI-Light',     'Segoe UI', 'Light',     300),
    ('Segoe UI Semilight (TrueType)', 'segoeuisl_system_mod.ttf', 'Segoe UI Semilight', 'Regular',   'Segoe UI Semilight', 'SegoeUI-Semilight', 'Segoe UI', 'Semilight', 350),
    ('Segoe UI Semibold (TrueType)',  'seguisb_system_mod.ttf',   'Segoe UI Semibold',  'Regular',   'Segoe UI Semibold',  'SegoeUI-Semibold',  'Segoe UI', 'Semibold',  600),
    ('Segoe UI Bold (TrueType)',      'segoeuib_system_mod.ttf',  'Segoe UI',           'Bold',      'Segoe UI Bold',      'SegoeUI-Bold',      'Segoe UI', 'Bold',      700),
    ('Segoe UI Black (TrueType)',     'seguibl_system_mod.ttf',   'Segoe UI Black',     'Regular',   'Segoe UI Black',     'SegoeUIBlack',      'Segoe UI', 'Black',     900),
]
VARIABLE_SLOT = ('Segoe UI Variable (TrueType)', 'SegUIVar_system_mod.ttf')
NAME_TARGETS = ((3, 1, 0x409), (3, 1, 0x40C), (1, 0, 0))


def installed_font_files():
    """Return {abs_path: (family, weight)} for every registered TTF/OTF."""
    import winreg

    found = {}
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
                if not isinstance(value, str) or not value.lower().endswith(FONT_EXTS):
                    continue
                # Never treat a previously generated impersonation file as a source,
                # otherwise a second run would "build from itself".
                if '_system_mod' in os.path.basename(value).lower():
                    continue
                path = value if os.path.isabs(value) else os.path.join(FONTS_DIR, value)
                if not os.path.exists(path) or path in found:
                    continue
                try:
                    font = TTFont(path, lazy=True)
                    families, weights = [], []
                    for rec in font['name'].names:
                        if rec.nameID in (1, 16):
                            families.append(rec.toUnicode())
                    weight = font['OS/2'].usWeightClass if 'OS/2' in font else 400
                    font.close()
                    if families:
                        found[path] = (families, weight)
                except Exception:
                    continue
    return found


def match_family(found, target):
    """Pick (weight -> path) for families equal to or prefixed by target."""
    target_l = target.lower()
    exact, prefixed = {}, {}
    for path, (families, weight) in found.items():
        for fam in families:
            fam_l = fam.lower()
            if fam_l == target_l:
                exact.setdefault(weight, path)
            elif fam_l.startswith(target_l + ' '):
                prefixed.setdefault(weight, path)
    merged = dict(prefixed)
    merged.update(exact)  # exact family wins over a style-suffixed one
    return merged


def nearest(weights, wanted):
    if not weights:
        return None
    return min(weights, key=lambda w: (abs(w - wanted), w))


def rewrite_names(font, nid1, nid2, nid4, nid6, nid16, nid17):
    name = font['name']
    values = {1: nid1, 2: nid2, 3: nid4 + ' : impersonated', 4: nid4, 6: nid6, 16: nid16, 17: nid17}
    name.names = [r for r in name.names if r.nameID not in values]
    for pid, eid, lid in NAME_TARGETS:
        for nid, text in values.items():
            rec = NameRecord()
            rec.nameID = nid
            rec.platformID = pid
            rec.platEncID = eid
            rec.langID = lid
            rec.string = text.encode('utf-16-be') if pid in (0, 3) else text.encode('mac_roman', 'replace')
            name.names.append(rec)


def apply_slot_metadata(font, weight, is_bold):
    os2 = font['OS/2']
    os2.usWeightClass = weight
    flags = os2.fsSelection & ~0x21  # clear italic + bold
    if is_bold:
        flags |= 0x20
        flags &= ~0x40
    else:
        flags |= 0x40
    os2.fsSelection = flags
    font['head'].macStyle = 0x01 if is_bold else 0x00


def build(args):
    found = installed_font_files()
    if args.regular:
        sources = {400: os.path.abspath(args.regular)}
        family = args.family or os.path.splitext(os.path.basename(args.regular))[0]
    else:
        if not args.family:
            sys.exit('ERROR: pass --family "Family Name" (or --regular path/to/font.ttf)')
        sources = match_family(found, args.family)
        family = args.family
        if not sources:
            families = sorted({f for fams, _ in found.values() for f in fams})
            close = difflib.get_close_matches(family, families, n=8, cutoff=0.4)
            sys.exit('ERROR: no installed font family matches %r.\nClosest installed families: %s\nRun list-font-families.py for the full list.'
                     % (family, ', '.join(close) if close else '(none)'))

    out_dir = os.path.abspath(args.out)
    os.makedirs(out_dir, exist_ok=True)

    slots = []
    for reg, out_name, n1, n2, n4, n6, n16, n17, weight in SLOTS:
        src_weight = nearest(list(sources), weight)
        if src_weight is None:
            continue
        src = sources[src_weight]
        font = TTFont(src)
        rewrite_names(font, n1, n2, n4, n6, n16, n17)
        apply_slot_metadata(font, weight, weight >= 600)
        if 'DSIG' in font:
            del font['DSIG']
        out_path = os.path.join(out_dir, out_name)
        font.save(out_path)
        glyphs = len(font.getGlyphOrder())
        font.close()
        slots.append({
            'reg': reg,
            'file': out_name,
            'weight': weight,
            'source': src,
            'source_weight': src_weight,
            'glyphs': glyphs,
        })
        note = '' if src_weight == weight else ' (nearest available: %d)' % src_weight
        print('built %-26s <- %-28s weight %s%s' % (out_name, os.path.basename(src), weight, note))

    regular = sources.get(nearest(list(sources), 400))
    spoof_name = os.path.join(out_dir, VARIABLE_SLOT[1])
    shutil.copyfile(regular, spoof_name)
    print('copied %-26s <- %s' % (VARIABLE_SLOT[1], os.path.basename(regular)))

    manifest = {
        'target_family': family,
        'created': time.strftime('%Y-%m-%dT%H:%M:%S%z'),
        'build_dir': out_dir,
        'slots': slots,
        'variable_slot': {
            'reg': VARIABLE_SLOT[0],
            'file': VARIABLE_SLOT[1],
            'source': regular,
        },
    }
    manifest_path = os.path.join(out_dir, 'manifest.json')
    with open(manifest_path, 'w', encoding='utf-8') as fh:
        json.dump(manifest, fh, ensure_ascii=False, indent=2)
    print('manifest -> %s' % manifest_path)
    print('OK: %d slots + 1 variable spoof from family %r' % (len(slots), family))


def main():
    ap = argparse.ArgumentParser(description='Build Segoe UI impersonation fonts from an installed family.')
    ap.add_argument('--family', help='installed font family name, e.g. "HarmonyOS Sans SC"')
    ap.add_argument('--regular', help='path to a Regular weight TTF/OTF (instead of --family)')
    ap.add_argument('--out', default=os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'build'),
                    help='output directory (default: skill ../build)')
    build(ap.parse_args())


if __name__ == '__main__':
    main()
