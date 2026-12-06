#!/usr/bin/env python3
"""Vendor fontTools into the skill, without pip (pip often fails under DSH's sandbox).

Downloads the universal wheel from PyPI and extracts it into ``<skill>/vendor``
so ``build-fonts.py`` can ``import fontTools`` without touching site-packages.

    python scripts/bootstrap-fonttools.py
    python scripts/bootstrap-fonttools.py --from-wheel C:\\path\\fonttools-*.whl
"""

import argparse
import io
import json
import os
import sys
import urllib.request
import zipfile

DEFAULT_DEST = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'vendor'))


def download_wheel():
    with urllib.request.urlopen('https://pypi.org/pypi/fonttools/json', timeout=60) as response:
        meta = json.load(response)
    wheels = [u for u in meta['urls'] if u['packagetype'] == 'bdist_wheel' and 'py3-none-any' in u['filename']]
    if not wheels:
        wheels = [u for u in meta['urls'] if u['packagetype'] == 'bdist_wheel']
    if not wheels:
        raise RuntimeError('no wheel found on PyPI for fonttools')
    wheel = wheels[0]
    print('downloading', wheel['filename'])
    with urllib.request.urlopen(wheel['url'], timeout=180) as response:
        data = response.read()
    print('downloaded %d bytes' % len(data))
    return data


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--dest', default=DEFAULT_DEST)
    ap.add_argument('--from-wheel', help='extract a local .whl instead of downloading')
    args = ap.parse_args()

    dest = os.path.abspath(args.dest)
    os.makedirs(dest, exist_ok=True)

    if args.from_wheel:
        with open(args.from_wheel, 'rb') as fh:
            data = fh.read()
        print('using local wheel %s (%d bytes)' % (args.from_wheel, len(data)))
    else:
        data = download_wheel()

    with zipfile.ZipFile(io.BytesIO(data)) as archive:
        archive.extractall(dest)

    if dest not in sys.path:
        sys.path.insert(0, dest)
    try:
        import fontTools
    except ImportError as exc:
        sys.exit('ERROR: extraction finished but fontTools still fails to import: %s' % exc)

    print('fontTools %s -> %s' % (fontTools.version, dest))


if __name__ == '__main__':
    main()
