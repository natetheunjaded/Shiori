#!/usr/bin/env python3
"""Generate a dependency-free Xcode project, compatible with Xcode 7.3 and later."""
import hashlib
import pathlib
import plistlib
import struct
import zlib

ROOT = pathlib.Path(__file__).resolve().parents[1]

def uid(value):
    return hashlib.sha1(value.encode()).hexdigest()[:24].upper()

def quote(value):
    return '"' + str(value).replace('\\', '\\\\').replace('"', '\\"') + '"'

def png(path, width, height, icon=False):
    """Original simple book mark, no third-party assets or imaging dependencies."""
    rows = bytearray()
    for y in range(height):
        rows.append(0)
        for x in range(width):
            if icon:
                color = (37, 122, 117)
                sx, sy = x / width, y / height
                if .26 < sx < .74 and .21 < sy < .78:
                    color = (249, 246, 234)
                if .46 < sx < .51 and .22 < sy < .78:
                    color = (216, 223, 208)
                if .58 < sx < .66 and .21 < sy < .52:
                    color = (209, 151, 102)
            else:
                color = (247, 247, 243)
            rows.extend(color)
    def chunk(kind, data):
        return struct.pack('!I', len(data)) + kind + data + struct.pack('!I', zlib.crc32(kind + data) & 0xffffffff)
    path.write_bytes(b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('!2I5B', width, height, 8, 2, 0, 0, 0)) + chunk(b'IDAT', zlib.compress(rows, 9)) + chunk(b'IEND', b''))

def assets():
    folder = ROOT / 'Shiori/Resources/Images'
    folder.mkdir(parents=True, exist_ok=True)
    for name, size in [('AppIcon60@2x',120),('AppIcon60@3x',180),('AppIcon76',76),('AppIcon76@2x',152),('AppIcon83.5@2x',167),('AppIcon29@2x',58),('AppIcon40@2x',80),('AppIcon1024',1024)]:
        png(folder / (name+'.png'), size, size, True)
    for name, width, height in [('Launch320@2x',640,960),('Launch568@2x',640,1136),('Launch375@2x',750,1334),('Launch414@3x',1242,2208),('LaunchPad',768,1024),('LaunchPad@2x',1536,2048),('LaunchPadLandscape',1024,768),('LaunchPadLandscape@2x',2048,1536)]:
        png(folder / (name+'.png'), width, height)

def generate():
    assets()
    objects = {}
    def add(name, body):
        objects[uid(name)] = body
        return uid(name)
    def array(values):
        return '(' + ', '.join(values) + (',' if values else '') + ')'
    sources, resources, refs = [], [], []
    for path in sorted((ROOT/'Shiori').rglob('*')):
        if not path.is_file():
            continue
        rel = path.relative_to(ROOT).as_posix()
        types = {'.m':'sourcecode.c.objc','.h':'sourcecode.c.h','.html':'text.html','.json':'text.json','.plist':'text.plist.xml','.png':'image.png','.pem':'text'}
        ref = add('ref:'+rel, 'isa = PBXFileReference; lastKnownFileType = '+types.get(path.suffix,'text')+'; path = '+quote(rel)+'; sourceTree = SOURCE_ROOT;')
        refs.append(ref)
        if path.suffix == '.m':
            sources.append(add('build:'+rel, 'isa = PBXBuildFile; fileRef = '+ref+';'))
        elif path.suffix in ('.html','.json','.png','.pem'):
            resources.append(add('build:'+rel, 'isa = PBXBuildFile; fileRef = '+ref+';'))
    frameworks = []
    for framework in ['UIKit','Foundation','CFNetwork','CoreGraphics','CoreText','QuartzCore','CoreFoundation','ImageIO','Security']:
        ref=add('framework:'+framework, 'isa = PBXFileReference; lastKnownFileType = wrapper.framework; name = '+framework+'.framework; path = System/Library/Frameworks/'+framework+'.framework; sourceTree = SDKROOT;')
        refs.append(ref)
        frameworks.append(add('link:'+framework,'isa = PBXBuildFile; fileRef = '+ref+';'))
    libref=add('libxml','isa = PBXFileReference; lastKnownFileType = "compiled.mach-o.dylib"; name = libxml2.dylib; path = usr/lib/libxml2.dylib; sourceTree = SDKROOT;')
    refs.append(libref)
    frameworks.append(add('linkxml','isa = PBXBuildFile; fileRef = '+libref+';'))
    product=add('product','isa = PBXFileReference; explicitFileType = wrapper.application; path = Shiori.app; sourceTree = BUILT_PRODUCTS_DIR;')
    productgroup=add('products','isa = PBXGroup; children = ('+product+',); name = Products; sourceTree = "<group>";')
    group=add('rootgroup','isa = PBXGroup; children = '+array(refs+[productgroup])+'; sourceTree = "<group>";')
    sp=add('sources','isa = PBXSourcesBuildPhase; buildActionMask = 2147483647; files = '+array(sources)+'; runOnlyForDeploymentPostprocessing = 0;')
    rp=add('resources','isa = PBXResourcesBuildPhase; buildActionMask = 2147483647; files = '+array(resources)+'; runOnlyForDeploymentPostprocessing = 0;')
    fp=add('frameworks','isa = PBXFrameworksBuildPhase; buildActionMask = 2147483647; files = '+array(frameworks)+'; runOnlyForDeploymentPostprocessing = 0;')
    project_configs, target_configs = [], []
    for mode in ('Debug','Release'):
        project_configs.append(add('project:'+mode, 'isa = XCBuildConfiguration; name = '+mode+'; buildSettings = {CLANG_ENABLE_OBJC_ARC = YES; CLANG_ENABLE_MODULES = NO; GCC_C_LANGUAGE_STANDARD = gnu11; SDKROOT = iphoneos; IPHONEOS_DEPLOYMENT_TARGET = 7.0; GCC_OPTIMIZATION_LEVEL = '+('0' if mode=='Debug' else 's')+'; DEBUG_INFORMATION_FORMAT = '+('dwarf' if mode=='Debug' else '"dwarf-with-dsym"')+';};'))
        target_configs.append(add('target:'+mode,'isa = XCBuildConfiguration; name = '+mode+'; buildSettings = {PRODUCT_NAME = Shiori; PRODUCT_BUNDLE_IDENTIFIER = org.shiori.reader; INFOPLIST_FILE = Shiori/Info.plist; IPHONEOS_DEPLOYMENT_TARGET = 7.0; TARGETED_DEVICE_FAMILY = "1,2"; ARCHS = "armv7 arm64"; VALID_ARCHS = "armv7 arm64 i386 x86_64"; ONLY_ACTIVE_ARCH = NO; ENABLE_BITCODE = NO; CODE_SIGN_IDENTITY = "iPhone Developer"; HEADER_SEARCH_PATHS = ("$(inherited)", "$(SRCROOT)/Shiori/Core", "$(SRCROOT)/Shiori/UI", "$(SRCROOT)/Shiori/App", "$(SDKROOT)/usr/include/libxml2",); OTHER_CFLAGS = ("$(inherited)", "-Werror=implicit-function-declaration", "-Werror=return-type",);};'))
    pc=add('projectconfigs','isa = XCConfigurationList; buildConfigurations = '+array(project_configs)+'; defaultConfigurationIsVisible = 0; defaultConfigurationName = Release;')
    tc=add('targetconfigs','isa = XCConfigurationList; buildConfigurations = '+array(target_configs)+'; defaultConfigurationIsVisible = 0; defaultConfigurationName = Release;')
    target=add('target','isa = PBXNativeTarget; buildConfigurationList = '+tc+'; buildPhases = '+array([sp,fp,rp])+'; buildRules = (); dependencies = (); name = Shiori; productName = Shiori; productReference = '+product+'; productType = "com.apple.product-type.application";')
    project=add('project','isa = PBXProject; attributes = {LastUpgradeCheck = 0730;}; buildConfigurationList = '+pc+'; compatibilityVersion = "Xcode 3.2"; developmentRegion = zh_CN; hasScannedForEncodings = 0; knownRegions = (zh_CN,en,); mainGroup = '+group+'; productRefGroup = '+productgroup+'; projectDirPath = ""; projectRoot = ""; targets = ('+target+',);')
    folder=ROOT/'Shiori.xcodeproj'
    folder.mkdir(exist_ok=True)
    (folder/'project.pbxproj').write_text('// !$*UTF8*$!\n{ archiveVersion = 1; classes = {}; objectVersion = 46; objects = {\n'+'\n'.join(key+' = {'+value+'};' for key,value in objects.items())+'\n}; rootObject = '+project+'; }\n')
    schemes=folder/'xcshareddata/xcschemes'
    schemes.mkdir(parents=True,exist_ok=True)
    (schemes/'Shiori.xcscheme').write_text('''<?xml version="1.0" encoding="UTF-8"?>
<Scheme LastUpgradeVersion="0730" version="1.3">
<BuildAction parallelizeBuildables="YES" buildImplicitDependencies="YES"><BuildActionEntries><BuildActionEntry buildForTesting="YES" buildForRunning="YES" buildForProfiling="YES" buildForArchiving="YES" buildForAnalyzing="YES"><BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="'''+target+'''" BuildableName="Shiori.app" BlueprintName="Shiori" ReferencedContainer="container:Shiori.xcodeproj"/></BuildActionEntry></BuildActionEntries></BuildAction>
<LaunchAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.IDEFoundation.Launcher.LLDB" launchStyle="0" useCustomWorkingDirectory="NO" ignoresPersistentStateOnLaunch="NO" debugDocumentVersioning="YES" allowLocationSimulation="YES"><BuildableProductRunnable runnableDebuggingMode="0"><BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="'''+target+'''" BuildableName="Shiori.app" BlueprintName="Shiori" ReferencedContainer="container:Shiori.xcodeproj"/></BuildableProductRunnable></LaunchAction>
<AnalyzeAction buildConfiguration="Debug"/><ArchiveAction buildConfiguration="Release" revealArchiveInOrganizer="YES"/>
</Scheme>''')
    settings=folder/'project.xcworkspace/xcshareddata'
    settings.mkdir(parents=True,exist_ok=True)
    (settings/'WorkspaceSettings.xcsettings').write_bytes(plistlib.dumps({'BuildLocationStyle':'CustomLocation','CustomBuildLocationType':'Absolute','CustomBuildProductsPath':str(ROOT.parent/'Build/Xcode/Products'),'CustomBuildIntermediatesPath':str(ROOT.parent/'Build/Xcode/Intermediates'),'DerivedDataLocationStyle':'CustomLocation','DerivedDataCustomLocation':str(ROOT.parent/'Cache/DerivedData')}))
    print('Generated', folder)

if __name__ == '__main__':
    generate()
