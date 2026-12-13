#!/usr/bin/env python3
"""Install this project's AppSync build and retain only relevant device diagnostics externally."""
import argparse
import datetime
import json
import pathlib
import subprocess
import time
import hashlib

import os
ROOT=pathlib.Path(__file__).resolve().parents[1]
LAB=ROOT.parent
DEFAULT_TOOLS=pathlib.Path(os.environ.get('LEGACY_IOS_KIT_BIN','/usr/local/bin'))

def run(command,timeout=20):
    result=subprocess.run([str(c) for c in command],stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True,timeout=timeout)
    return result.returncode,result.stdout

def main():
    parser=argparse.ArgumentParser()
    parser.add_argument('--tools',type=pathlib.Path,default=DEFAULT_TOOLS)
    parser.add_argument('--ipa',type=pathlib.Path,default=LAB/'Build/Shiori-iOS7-8-AppSync.ipa')
    args=parser.parse_args()
    folder=LAB/'Build/DeviceDiagnostics'; folder.mkdir(parents=True,exist_ok=True)
    code,version=run([args.tools/'ideviceinfo','-k','ProductVersion'])
    if code: raise SystemExit(version)
    _,model=run([args.tools/'ideviceinfo','-k','ProductType'])
    report={'date':datetime.datetime.now(datetime.timezone.utc).isoformat(),'model':model.strip(),'version':version.strip(),'ipa':str(args.ipa),'sha256':hashlib.sha256(args.ipa.read_bytes()).hexdigest()}
    # Avoid dumping unrelated device logs. Installation services are sufficient to diagnose LS errors.
    with (folder/'installation-services.log').open('w') as log:
        relay=subprocess.Popen([str(args.tools/'idevicesyslog'),'--syslog-relay','--no-colors','-p','installd|lsd|mobile_installation_proxy|misagent','-m','org.shiori.reader'],stdout=log,stderr=subprocess.STDOUT)
        try:
            code,output=run([args.tools/'ideviceinstaller','install',args.ipa],timeout=50)
            (folder/'installer-output.txt').write_text(output)
            print(output,end='')
            time.sleep(2)
        finally:
            relay.terminate()
            try: relay.wait(timeout=4)
            except subprocess.TimeoutExpired: relay.kill()
    report['installerExitCode']=code
    list_code,listing=run([args.tools/'ideviceinstaller','list','-b','org.shiori.reader'])
    report['registered']='org.shiori.reader' in listing and list_code==0
    report['registeredOutput']=listing
    report['installed']=code==0 and 'Install: Complete' in output and report['registered']
    name='install-'+report['model']+'-iOS'+report['version']+('-passed' if report['installed'] else '-failed')
    (folder/(name+'.json')).write_text(json.dumps(report,ensure_ascii=False,indent=2)+'\n')
    (folder/(name+'.txt')).write_text(output)
    (folder/'device-install-report.json').write_text(json.dumps(report,ensure_ascii=False,indent=2)+'\n')
    print('Device:',report['model'],'iOS',report['version'])
    print('Installed:',report['installed'],'Registered:',report['registered'])
    print('Diagnostics:',folder)
    raise SystemExit(0 if report['installed'] else 1)

if __name__=='__main__': main()
