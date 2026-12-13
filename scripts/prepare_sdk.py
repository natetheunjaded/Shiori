#!/usr/bin/env python3
"""Prepare device-only link stubs from two complementary public legacy SDK mirrors.

The mirrors combine device and simulator archs in TAPI v1 files, which modern ld
misidentifies. Keep device archs and combine the actual ARM32/ARM64 unwind exports.
Original checkouts are left intact. No library binaries are added to the app.
"""
import pathlib
import re
import shutil

LAB=pathlib.Path(__file__).resolve().parents[2]
SOURCE=LAB/'Toolchains/Reference-SDKs/iPhoneOS10.3.sdk'
OTHER=LAB/'Toolchains/iOS-SDKs/iPhoneOS10.3.sdk'
DEST=LAB/'Toolchains/iPhoneOS10.3-compat.sdk'

def device_archs(match):
    values=[v.strip() for v in match.group(2).split(',') if v.strip() not in ('i386','x86_64')]
    return match.group(1)+'[ '+', '.join(values)+' ]'

def main():
    if not SOURCE.exists() or not OTHER.exists():
        raise SystemExit('Both reference SDK checkouts are required; see docs/BUILD.md')
    if not DEST.exists():
        shutil.copytree(SOURCE,DEST,symlinks=True)
    for path in DEST.rglob('*.tbd'):
        if path.is_symlink():
            continue
        text=path.read_text()
        text=re.sub(r'(archs:\s*)\[([^\]]*)\]',device_archs,text)
        path.write_text(text)
    original=(SOURCE/'usr/lib/system/libunwind.tbd').read_text()
    arm64=(OTHER/'usr/lib/system/libunwind.tbd').read_text()
    symbols32=re.search(r'symbols:\s*\[([^\]]*)\]',original,re.S).group(1)
    symbols64=re.search(r'symbols:\s*\[([^\]]*)\]',arm64,re.S).group(1)
    (DEST/'usr/lib/system/libunwind.tbd').write_text('''--- !tapi-tbd-v2
archs: [ armv7, armv7s, arm64 ]
platform: ios
install-name: /usr/lib/system/libunwind.dylib
current-version: 126.5.1
compatibility-version: 1
exports:
  - archs: [ armv7, armv7s ]
    symbols: [ '''+symbols32+''' ]
  - archs: [ arm64 ]
    symbols: [ '''+symbols64+''' ]
...
''')
    print('Prepared device SDK:',DEST)

if __name__=='__main__':
    main()
