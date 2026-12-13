#!/usr/bin/env python3
"""Anonymous GET checks through the same Objective-C transport used by the iOS app."""
import os,pathlib,subprocess
ROOT=pathlib.Path(__file__).resolve().parents[1]
LAB=ROOT.parent

def main():
    folder=LAB/'Build/Tests'; folder.mkdir(parents=True,exist_ok=True)
    env=dict(os.environ,TMPDIR=str(LAB/'Temp'),CLANG_MODULE_CACHE_PATH=str(LAB/'Cache/Clang'))
    sdk=subprocess.check_output(['xcrun','--sdk','macosx','--show-sdk-path'],text=True).strip()
    sources=[ROOT/'tests/NetworkLiveTests.m']+[ROOT/'Shiori/Core'/name for name in ['SHClient.m','SHNetworkPolicy.m','SHHTMLParser.m','SHModels.m','SHStore.m','SHImagePolicy.m','SHImageLoader.m']]
    command=['clang','-fobjc-arc','-fblocks','-Wno-deprecated-declarations','-I',ROOT/'Shiori/Core','-I',sdk+'/usr/include/libxml2',*sources,'-framework','Foundation','-framework','Security','-framework','CoreFoundation','-framework','ImageIO','-framework','CoreGraphics','-lxml2','-o',folder/'NetworkLiveTests']
    subprocess.run([str(v) for v in command],env=env,check=True)
    subprocess.run([str(folder/'NetworkLiveTests'),str(LAB/'Build/NetworkDiagnostics/production-transport.json')],env=env,check=True)

if __name__=='__main__': main()
