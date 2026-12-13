#!/usr/bin/env python3
"""Read-only probes: retain response fixtures outside the project and report protocol failures."""
import concurrent.futures
import json
import pathlib
import re
import subprocess
import urllib.parse

LAB=pathlib.Path(__file__).resolve().parents[2]
FOLDER=LAB/'Build/NetworkDiagnostics'

def probe(name,url):
    result=subprocess.run(['curl','-sS','--location','--max-redirs','4','--max-time','18','--user-agent','Mozilla/5.0 (iPhone; CPU iPhone OS 8_4 like Mac OS X) AppleWebKit/600.1.4 Mobile/12H143','--header','Accept: text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8','--dump-header',str(FOLDER/(name+'.headers')),'--output',str(FOLDER/(name+'.body')),'--write-out','%{http_code}\n%{url_effective}\n%{ssl_verify_result}',url],stdout=subprocess.PIPE,stderr=subprocess.PIPE,text=True)
    body=(FOLDER/(name+'.body')).read_bytes() if (FOLDER/(name+'.body')).exists() else b''
    try: text=body.decode('utf-8')
    except UnicodeDecodeError: text=body.decode('gb18030',errors='replace')
    (FOLDER/(name+'.txt')).write_text(text)
    challenge='Just a moment' in text or '__cf_chl_' in text
    row={'name':name,'url':url,'curl':result.returncode,'response':result.stdout.strip().splitlines(),'error':result.stderr.strip(),'bytes':len(body),'challenge':challenge,'title':re.findall(r'<title>(.*?)</title>',text,re.S)[:1]}
    print(json.dumps(row,ensure_ascii=False))
    return row

def main():
    FOLDER.mkdir(parents=True,exist_ok=True)
    urls={
        'cc-detail':'https://www.wenku8.cc/book/1.htm',
        'cc-catalogue':'https://www.wenku8.cc/modules/article/reader.php?aid=1',
        'cc-static-catalogue':'https://www.wenku8.cc/novel/0/1/index.htm',
        'cc-tags':'https://www.wenku8.cc/modules/article/tags.php',
        'cc-login':'https://www.wenku8.cc/login.php',
        'cc-rank':'https://www.wenku8.cc/modules/article/toplist.php?sort=lastupdate&page=1',
        'cc-cert':'https://www.wenku8.cc/checkcode.php',
        'cc-user':'https://www.wenku8.cc/userdetail.php',
        'net-detail':'https://www.wenku8.net/book/1.htm',
        'cc-api':'https://www.wenku8.cc/api.php',
        'cc-chapter':'https://www.wenku8.cc/novel/0/1/2.htm',
    }
    with concurrent.futures.ThreadPoolExecutor(max_workers=4) as executor:
        rows=list(executor.map(lambda item:probe(*item),urls.items()))
    (FOLDER/'probe-results.json').write_text(json.dumps(rows,ensure_ascii=False,indent=2)+'\n')
    for host in ['www.wenku8.cc','app.wenku8.com']:
        result=subprocess.run(['openssl','s_client','-connect',host+':443','-servername',host,'-showcerts'],input=b'',stdout=subprocess.PIPE,stderr=subprocess.PIPE,timeout=15)
        certificates=re.findall(rb'-----BEGIN CERTIFICATE-----.*?-----END CERTIFICATE-----',result.stdout,re.S)
        for index,pem in enumerate(certificates):
            cert=subprocess.run(['openssl','x509','-noout','-subject','-issuer','-dates','-ext','subjectAltName'],input=pem,stdout=subprocess.PIPE,stderr=subprocess.PIPE)
            print(host,index,cert.stdout.decode(errors='replace').strip())
            (FOLDER/(host+'-'+str(index)+'.pem')).write_bytes(pem+b'\n')

if __name__=='__main__': main()
