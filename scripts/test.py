#!/usr/bin/env python3
import os
import pathlib
import subprocess
import tempfile

ROOT=pathlib.Path(__file__).resolve().parents[1]
LAB=ROOT.parent

def run(command,env):
    if command[0]=='clang' and 'ImageIO' in command and 'CoreGraphics' not in command:
        command=[*command,'-framework','CoreGraphics']
    subprocess.run([str(value) for value in command],env=env,check=True)

def main():
    for folder in [LAB/'Build/Tests',LAB/'Temp',LAB/'Cache/Clang']:
        folder.mkdir(parents=True,exist_ok=True)
    env=dict(os.environ,TMPDIR=str(LAB/'Temp'),CLANG_MODULE_CACHE_PATH=str(LAB/'Cache/Clang'))
    sdk=subprocess.check_output(['xcrun','--sdk','macosx','--show-sdk-path'],text=True).strip()
    binary=LAB/'Build/Tests/CoreTests'
    sources=[ROOT/'tests/CoreTests.m']+[ROOT/'Shiori/Core'/name for name in ['SHModels.m','SHHTMLParser.m','SHStore.m','SHImagePolicy.m']]
    run(['clang','-fobjc-arc','-fblocks','-Wall','-Wextra','-Wno-unused-parameter','-Wno-deprecated-declarations','-I',ROOT/'Shiori/Core','-I',sdk+'/usr/include/libxml2',*sources,'-framework','Foundation','-framework','CoreFoundation','-framework','ImageIO','-lxml2','-o',binary],env)
    with tempfile.TemporaryDirectory(prefix='shiori-tests-',dir=LAB/'Temp') as directory:
        run([binary,directory],env)
    shelf=LAB/'Build/Tests/ShelfRefreshTests'
    sources=[ROOT/'tests/ShelfRefreshTests.m']+[ROOT/'Shiori/Core'/name for name in ['SHModels.m','SHHTMLParser.m','SHStore.m','SHShelfRefresher.m','SHImagePolicy.m']]
    run(['clang','-fobjc-arc','-fblocks','-Wall','-Wextra','-Wno-unused-parameter','-Wno-deprecated-declarations','-I',ROOT/'Shiori/Core','-I',sdk+'/usr/include/libxml2',*sources,'-framework','Foundation','-framework','CoreFoundation','-framework','ImageIO','-lxml2','-o',shelf],env)
    with tempfile.TemporaryDirectory(prefix='shiori-shelf-',dir=LAB/'Temp') as directory:
        run([shelf,directory],env)
    preferences=LAB/'Build/Tests/PreferencesAndShelfTests'
    sources=[ROOT/'tests/PreferencesAndShelfTests.m']+[ROOT/'Shiori/Core'/name for name in ['SHModels.m','SHHTMLParser.m','SHStore.m','SHReaderSettings.m','SHShelfQuery.m','SHImagePolicy.m']]
    run(['clang','-fobjc-arc','-fblocks','-Wall','-Wextra','-Wno-unused-parameter','-Wno-deprecated-declarations','-I',ROOT/'Shiori/Core','-I',sdk+'/usr/include/libxml2',*sources,'-framework','Foundation','-framework','CoreFoundation','-framework','ImageIO','-lxml2','-o',preferences],env)
    with tempfile.TemporaryDirectory(prefix='shiori-preferences-',dir=LAB/'Temp') as directory:
        run([preferences,directory],env)
    native=LAB/'Build/Tests/NativeReaderTests'
    sources=[ROOT/'tests/NativeReaderTests.m']+[ROOT/'Shiori/Core'/name for name in ['SHModels.m','SHReaderDocument.m','SHNativeLayout.m']]
    run(['clang','-fobjc-arc','-fblocks','-Wall','-Wextra','-Wno-unused-parameter','-Wno-deprecated-declarations','-I',ROOT/'Shiori/Core','-I',sdk+'/usr/include/libxml2',*sources,'-framework','Foundation','-framework','CoreText','-framework','CoreGraphics','-framework','ImageIO','-lxml2','-o',native],env)
    run([native,LAB/'Build/Tests'],env)
    scheduler=LAB/'Build/Tests/LayoutSchedulerTests'
    sources=[ROOT/'tests/LayoutSchedulerTests.m']+[ROOT/'Shiori/Core'/name for name in ['SHModels.m','SHReaderDocument.m','SHNativeLayout.m','SHLayoutScheduler.m']]
    run(['clang','-fobjc-arc','-fblocks','-Wall','-Wextra','-Wno-unused-parameter','-Wno-deprecated-declarations','-I',ROOT/'Shiori/Core','-I',sdk+'/usr/include/libxml2',*sources,'-framework','Foundation','-framework','CoreText','-framework','CoreGraphics','-lxml2','-o',scheduler],env)
    run([scheduler,LAB/'Build/Tests'],env)
    network=LAB/'Build/Tests/NetworkTests'
    sources=[ROOT/'tests/NetworkTests.m']+[ROOT/'Shiori/Core'/name for name in ['SHModels.m','SHHTMLParser.m','SHNetworkPolicy.m','SHImagePolicy.m']]
    run(['clang','-fobjc-arc','-fblocks','-Wall','-Wextra','-Wno-unused-parameter','-Wno-deprecated-declarations','-I',ROOT/'Shiori/Core','-I',sdk+'/usr/include/libxml2',*sources,'-framework','Foundation','-framework','Security','-framework','CoreFoundation','-framework','ImageIO','-lxml2','-o',network],env)
    run([network,LAB/'Build/NetworkDiagnostics',ROOT/'Shiori/Resources/Certificates/ISRGRootX1.pem'],env)
    features=LAB/'Build/Tests/ReaderFeaturesTests'
    sources=[ROOT/'tests/ReaderFeaturesTests.m']+[ROOT/'Shiori/Core'/name for name in ['SHModels.m','SHHTMLParser.m','SHReaderSettings.m','SHCatalogue.m','SHReaderStatus.m','SHImagePolicy.m']]
    run(['clang','-fobjc-arc','-fblocks','-Wall','-Wextra','-Wno-unused-parameter','-Wno-deprecated-declarations','-I',ROOT/'Shiori/Core','-I',sdk+'/usr/include/libxml2',*sources,'-framework','Foundation','-framework','ImageIO','-framework','CoreGraphics','-lxml2','-o',features],env)
    run([features],env)
    downloads=LAB/'Build/Tests/DownloadTests'
    sources=[ROOT/'tests/DownloadTests.m']+[ROOT/'Shiori/Core'/name for name in ['SHModels.m','SHHTMLParser.m','SHBiliNovelParser.m','SHStore.m','SHClient.m','SHNetworkPolicy.m','SHImagePolicy.m','SHImageLoader.m','SHDownloadManager.m']]
    run(['clang','-fobjc-arc','-fblocks','-Wall','-Wextra','-Wno-unused-parameter','-Wno-deprecated-declarations','-I',ROOT/'Shiori/Core','-I',sdk+'/usr/include/libxml2',*sources,'-framework','Foundation','-framework','ImageIO','-framework','Security','-framework','CoreFoundation','-lxml2','-o',downloads],env)
    with tempfile.TemporaryDirectory(prefix='shiori-download-',dir=LAB/'Temp') as directory:
        run([downloads,directory],env)
    images=LAB/'Build/Tests/ImageLoaderTests'
    sources=[ROOT/'tests/ImageLoaderTests.m']+[ROOT/'Shiori/Core'/name for name in ['SHModels.m','SHHTMLParser.m','SHStore.m','SHImagePolicy.m','SHImageLoader.m']]
    run(['clang','-fobjc-arc','-fblocks','-Wall','-Wextra','-Wno-unused-parameter','-Wno-deprecated-declarations','-I',ROOT/'Shiori/Core','-I',sdk+'/usr/include/libxml2',*sources,'-framework','Foundation','-framework','ImageIO','-framework','CoreGraphics','-framework','CoreFoundation','-lxml2','-o',images],env)
    with tempfile.TemporaryDirectory(prefix='shiori-images-',dir=LAB/'Temp') as directory:
        run([images,directory],env)

if __name__=='__main__':
    main()
