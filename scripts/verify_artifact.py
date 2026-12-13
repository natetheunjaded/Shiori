#!/usr/bin/env python3
"""Check the device Mach-O and packaged resources, without an iOS runtime."""
import json
import pathlib
import plistlib
import re
import subprocess
import zipfile
import hashlib
import os
import tempfile
from macho import inspect

ROOT=pathlib.Path(__file__).resolve().parents[1]
BUILD=ROOT.parent/'Build'

def output(command):
    return subprocess.check_output([str(v) for v in command],text=True)

def signature(app,info):
    subprocess.run(['codesign','--verify','--deep','--strict',str(app)],check=True,stdout=subprocess.PIPE,stderr=subprocess.PIPE)
    for entry in inspect((app/'Shiori').read_bytes()):
        entitlements=entry.get('entitlements',{})
        assert entitlements.get('application-identifier')==info['CFBundleIdentifier'] or entitlements.get('application-identifier','').endswith('.'+info['CFBundleIdentifier']), 'missing or mismatched application-identifier: '+entry['arch']

def main():
    app=BUILD/'Payload/Shiori.app'
    info=plistlib.loads((app/'Info.plist').read_bytes())
    build=json.loads((BUILD/'build-report.json').read_text())
    assert info['MinimumOSVersion']=='7.0'
    archs=output(['lipo','-archs',app/'Shiori']).split()
    assert sorted(archs)==['arm64','armv7'],archs
    checks=[]
    binary=(app/'Shiori').read_bytes()
    for entry in inspect(binary):
        arch=entry['arch']
        commands=output(['otool','-arch',arch,'-l',app/'Shiori'])
        assert re.search(r'cmd LC_VERSION_MIN_IPHONEOS\s+cmdsize \d+\s+version 7\.0',commands)
        assert '/WebKit.framework/' not in commands,'unexpected web reader dependency'
        assert entry['minimumOS']==0x70000
        assert 0x80000034 not in entry['commands'],'chained fixups unsupported on old dyld'
        if build['signed']:
            assert any(cd['hashType']==1 for cd in entry['codeDirectories']), 'missing iOS 7/8 SHA-1 signature'
        undefined=output(['nm','-arch',arch,'-u',app/'Shiori'])
        assert '_objc_opt_' not in undefined,'modern Objective-C runtime dependency'
        assert '_OBJC_CLASS_$_WKWebView' not in undefined
        assert '_CTRubyAnnotationCreate' not in undefined,'iOS 8 ruby must be resolved dynamically for iOS 7'
        checks.append(arch+': iOS 7.0, native Core Text, '+('SHA-1 entitlement verified' if build['signed'] else 'unsigned'))
    for resource in ['SampleLibrary.json','AppIcon60@2x.png','Launch568@2x.png','ISRGRootX1.pem']:
        assert (app/resource).is_file(),resource
    assert not (app/'Reader.html').exists()
    reader_source=(ROOT/'Shiori/UI/SHReaderController.m').read_text()+(ROOT/'Shiori/UI/SHNativeReaderView.m').read_text()
    assert 'WebView' not in reader_source and 'JavaScript' not in reader_source
    assert 'WebKit' not in (ROOT/'Shiori.xcodeproj/project.pbxproj').read_text()
    assert len(json.loads((app/'SampleLibrary.json').read_text()))==2
    assert (app/'Shiori').stat().st_mode & 0o111
    ipa=pathlib.Path(build['ipa'])
    if build['signed']: signature(app,info)
    with zipfile.ZipFile(ipa) as archive:
        assert archive.testzip() is None
        assert archive.read('Payload/Shiori.app/Shiori')==(app/'Shiori').read_bytes()
        assert archive.getinfo('Payload/Shiori.app/Shiori').external_attr >> 16 & 0o111
        assert archive.getinfo('Payload/').is_dir()
        assert archive.getinfo('Payload/Shiori.app/').is_dir()
        # A valid signature in the build folder is insufficient if the zip drops or changes sealed files.
        with tempfile.TemporaryDirectory(prefix='shiori-ipa-',dir=ROOT.parent/'Temp') as unpacked:
            archive.extractall(unpacked)
            unpacked_app=pathlib.Path(unpacked)/'Payload/Shiori.app'
            os.chmod(unpacked_app/'Shiori',0o755)
            if build['signed']: signature(unpacked_app,info)
    for plist in [ROOT/'Shiori/Info.plist',ROOT/'Shiori.xcodeproj/project.pbxproj']:
        output(['plutil','-lint',plist])
    print('PASS: device artifact checks; '+ '; '.join(checks))
    print('IPA:',ipa,'('+str(ipa.stat().st_size)+' bytes)')
    (BUILD/'artifact-verification.json').write_text(json.dumps({'architectures':archs,'minimumOS':'7.0','nativeReader':True,'signature':build['signing'],'applicationIdentifier':'verified' if build['signed'] else 'missing (unsigned)','resources':'passed','ipa':'valid','sha256':hashlib.sha256(ipa.read_bytes()).hexdigest(),'sizeBytes':ipa.stat().st_size},indent=2)+'\n')

if __name__=='__main__':
    main()
