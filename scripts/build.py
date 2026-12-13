#!/usr/bin/env python3
"""Build armv7 + arm64 iOS 7 app using CLT and an external SDK, without Xcode."""
import argparse
import concurrent.futures
import os
import pathlib
import plistlib
import shutil
import subprocess
import zipfile
import json
import datetime

def package(app,ipa,output):
    # Explicit directory entries and Unix permissions make the archive consistent across old IPA installers.
    with zipfile.ZipFile(ipa,'w',zipfile.ZIP_DEFLATED) as archive:
        for folder in [app.parent,app]+sorted(path for path in app.rglob('*') if path.is_dir()):
            entry=zipfile.ZipInfo(folder.relative_to(output).as_posix()+'/')
            entry.create_system=3
            entry.external_attr=(0o40755 << 16) | 0x10
            archive.writestr(entry,b'')
        for path in sorted(app.rglob('*')):
            if path.is_file():
                archive.write(path,path.relative_to(output).as_posix())

ROOT = pathlib.Path(__file__).resolve().parents[1]
LAB = ROOT.parent

def run(command, env):
    result = subprocess.run([str(c) for c in command], env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    if result.stdout:
        print(result.stdout, end='')
    if result.returncode:
        raise RuntimeError('Command failed: ' + ' '.join(str(c) for c in command))

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--sdk', default=str(LAB/'Toolchains/iPhoneOS10.3-compat.sdk'))
    parser.add_argument('--arch', choices=['armv7','arm64','universal'], default='universal')
    parser.add_argument('--identity', help='Development signing identity; omit for the AppSync package')
    parser.add_argument('--profile', help='Provisioning profile path, when signing for a stock device')
    parser.add_argument('--signing',choices=['appsync','unsigned'],default='appsync',help='Default: SHA-1 ad hoc signature for a jailbroken device with AppSync')
    args = parser.parse_args()
    if bool(args.identity) != bool(args.profile):
        parser.error('--identity and --profile must be supplied together')
    sdk = pathlib.Path(args.sdk)
    if not (sdk/'System/Library/Frameworks/UIKit.framework').exists():
        parser.error('iOS SDK not found: ' + str(sdk))
    output = LAB/'Build'
    temp = LAB/'Temp'
    cache = LAB/'Cache/Clang'
    for folder in [output,temp,cache]:
        folder.mkdir(parents=True,exist_ok=True)
    env = dict(os.environ, TMPDIR=str(temp), CLANG_MODULE_CACHE_PATH=str(cache))
    app = output/'Payload/Shiori.app'
    if app.exists():
        shutil.rmtree(app)
    app.mkdir(parents=True,exist_ok=True)
    includes = [ROOT/'Shiori/Core',ROOT/'Shiori/UI',ROOT/'Shiori/App',sdk/'usr/include/libxml2']
    flags = ['-isysroot',sdk,'-fobjc-arc','-fblocks','-std=gnu11','-Os','-Wall','-Wextra','-Wno-unused-parameter','-Werror=return-type','-Werror=implicit-function-declaration','-Werror=objc-method-access']
    for include in includes:
        flags += ['-I',include]
    sources = sorted((ROOT/'Shiori').rglob('*.m'))
    binaries=[]
    for arch in (['armv7','arm64'] if args.arch=='universal' else [args.arch]):
        objects=output/'Objects'/arch
        objects.mkdir(parents=True,exist_ok=True)
        commands=[]
        for source in sources:
            obj=objects/(source.stem+'.o')
            commands.append(['clang','-target',arch+'-apple-ios7.0',*flags,'-c',source,'-o',obj])
        print('Compiling',arch,len(sources),'files')
        with concurrent.futures.ThreadPoolExecutor(max_workers=3) as executor:
            futures=[executor.submit(run,cmd,env) for cmd in commands]
            for future in futures:
                future.result()
        binary=output/('Shiori-'+arch)
        # iOS 7 has the ARC runtime. Avoid the optional arclite shim missing from CLT.
        link=['clang','-target',arch+'-apple-ios7.0','-isysroot',sdk,'-Wl,-no_adhoc_codesign','-Wl,-no_fixup_chains',*sorted(objects.glob('*.o')),'-o',binary,'-lxml2','-lobjc']
        for framework in ['UIKit','Foundation','CFNetwork','CoreGraphics','CoreText','QuartzCore','CoreFoundation','ImageIO','Security']:
            link += ['-framework',framework]
        run(link,env)
        binaries.append(binary)
    run(['lipo','-create',*binaries,'-output',app/'Shiori'],env)
    (app/'Shiori').chmod(0o755)
    with (ROOT/'Shiori/Info.plist').open('rb') as file:
        info=plistlib.load(file)
    info['DTPlatformName']='iphoneos'
    info['CFBundleSupportedPlatforms']=['iPhoneOS']
    info['DTSDKName']='iphoneos10.3'
    info['DTPlatformVersion']='10.3'
    (app/'Info.plist').write_bytes(plistlib.dumps(info,fmt=plistlib.FMT_BINARY))
    (app/'PkgInfo').write_bytes(b'APPL????')
    for resource in (ROOT/'Shiori/Resources').rglob('*'):
        if resource.is_file():
            shutil.copy2(resource,app/resource.name)
    if args.profile:
        shutil.copy2(args.profile,app/'embedded.mobileprovision')
    if args.identity:
        profile_data=subprocess.check_output(['security','cms','-D','-i',args.profile],env=env)
        profile=plistlib.loads(profile_data)
        entitlements=profile.get('Entitlements',{})
        application_id=entitlements.get('application-identifier','')
        if not application_id.endswith('.'+info['CFBundleIdentifier']) and not application_id.endswith('.*'):
            parser.error('profile App ID does not match '+info['CFBundleIdentifier'])
        team=profile.get('TeamIdentifier',[application_id.split('.')[0]])[0]
        entitlements['application-identifier']=team+'.'+info['CFBundleIdentifier']
        entitlements['keychain-access-groups']=[value.replace('.*','.'+info['CFBundleIdentifier']) for value in entitlements.get('keychain-access-groups',[])]
        entitlement_file=temp/'Shiori-entitlements.plist'
        entitlement_file.write_bytes(plistlib.dumps(entitlements))
        run(['codesign','--force','--sign',args.identity,'--digest-algorithm=sha1,sha256','--entitlements',entitlement_file,app],env)
    elif args.signing=='appsync':
        entitlement_file=temp/'Shiori-appsync-entitlements.plist'
        entitlement_file.write_bytes(plistlib.dumps({'application-identifier':info['CFBundleIdentifier'],'get-task-allow':True}))
        run(['codesign','--force','--sign','-','--digest-algorithm=sha1','--timestamp=none','--entitlements',entitlement_file,app],env)
    signed=bool(args.identity) or args.signing=='appsync'
    if signed:
        run(['codesign','--verify','--deep','--strict','--verbose=2',app],env)
    name='Shiori-signed.ipa' if args.identity else ('Shiori-iOS7-8-AppSync.ipa' if args.signing=='appsync' else 'Shiori-unsigned.ipa')
    ipa=output/name
    package(app,ipa,output)
    versioned=output/(name.replace('Shiori-', 'Shiori-'+info['CFBundleShortVersionString']+'-',1))
    shutil.copy2(ipa,versioned)
    print('App:',app)
    print('IPA:',ipa)
    print('Versioned IPA:',versioned)
    print('Signing:',args.identity or ('SHA-1 ad hoc; jailbroken device + AppSync' if signed else 'unsigned'))
    report={'builtAt':datetime.datetime.now(datetime.timezone.utc).isoformat(),'sdk':str(sdk),'architectures':['armv7','arm64'] if args.arch=='universal' else [args.arch],'minimumOS':'7.0','version':info['CFBundleShortVersionString'],'signed':signed,'signing':'provisioned' if args.identity else args.signing,'reader':'native Core Text','ipa':str(ipa),'versionedIPA':str(versioned),'app':str(app)}
    (output/'build-report.json').write_text(json.dumps(report,ensure_ascii=False,indent=2)+'\n')

if __name__=='__main__':
    main()
