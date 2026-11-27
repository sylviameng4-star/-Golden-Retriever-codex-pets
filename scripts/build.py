#!/usr/bin/env python3
"""Build only this public distribution; never access the original author's signing keychain."""
import argparse,os,pathlib,plistlib,shutil,subprocess
p=argparse.ArgumentParser();p.add_argument('--identity',help='Your own Apple Developer ID Application identity');p.add_argument('--arch',choices=['arm64','x86_64'],default=None);a=p.parse_args()
r=pathlib.Path(__file__).resolve().parents[1];app=r/'dist/毛毛.app';contents=app/'Contents'
if app.exists():shutil.rmtree(app)
(contents/'MacOS').mkdir(parents=True,exist_ok=True)
shutil.copytree(r/'Resources',contents/'Resources',copy_function=shutil.copyfile);shutil.copyfile(r/'Info.plist',contents/'Info.plist')
(r/'.build/cache').mkdir(parents=True,exist_ok=True)
cmd=['xcrun','swiftc',*map(str,sorted((r/'Sources').glob('*.swift'))),'-o',str(contents/'MacOS/Maomao'),'-module-cache-path',str(r/'.build/cache')]
if a.arch:cmd+=['-target',a.arch+'-apple-macos15.0']
for framework in ['AppKit','SwiftUI','EventKit','CoreServices','ApplicationServices']:cmd+=['-framework',framework]
cmd+=['-lsqlite3'];subprocess.run(cmd,check=True)
if a.identity:
 subprocess.run(['codesign','--force','--options','runtime','--timestamp','--sign',a.identity,str(app)],check=True)
 subprocess.run(['codesign','--verify','--deep','--strict',str(app)],check=True)
else:print('Development build only: no Developer ID signature or notarization. Do not advertise this as a verified release.')
print(app)
