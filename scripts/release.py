#!/usr/bin/env python3
"""Universal Developer ID release. Credentials stay in the user's Keychain."""
import argparse,hashlib,json,pathlib,shutil,subprocess,sys,tempfile

def run(*args,**kwargs):
    return subprocess.run(list(map(str,args)),check=True,**kwargs)

def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('--identity',required=True,help='Developer ID Application: Name (TEAMID)')
    p.add_argument('--profile',help='Existing notarytool Keychain profile name, not a password')
    p.add_argument('--notarize',action='store_true',help='Submit the signed app to Apple, staple and assess it')
    a=p.parse_args()
    if not a.identity.startswith('Developer ID Application:'):
        p.error('An Apple-issued Developer ID Application identity is required; local/self-signed identities are not accepted.')
    if a.notarize and not a.profile:p.error('--notarize requires your existing --profile')
    root=pathlib.Path(__file__).resolve().parents[1]
    identities=subprocess.check_output(['security','find-identity','-v','-p','codesigning'],text=True)
    if '"'+a.identity+'"' not in identities:raise SystemExit('Developer ID identity and private key were not found in the current signing keychain.')
    run(sys.executable,root/'scripts/check-public.py')
    app=root/'dist/毛毛.app';binary=app/'Contents/MacOS/Maomao'
    with tempfile.TemporaryDirectory(prefix='maomao-universal-') as temporary:
        copies=[]
        for arch in ['arm64','x86_64']:
            run(sys.executable,root/'scripts/build.py','--arch',arch)
            copy=pathlib.Path(temporary)/arch;shutil.copyfile(binary,copy);copies.append(copy)
        run('lipo','-create',*copies,'-output',binary)
    run('lipo','-verify_arch','arm64','x86_64',binary)
    run('codesign','--force','--options','runtime','--timestamp','--sign',a.identity,app)
    run('codesign','--verify','--deep','--strict',app)
    run(sys.executable,root/'scripts/package.py')
    original=root/'dist/Maomao-macOS.zip'
    if not a.notarize:
        print('Signed universal app prepared; NOT notarized. Do not publish as a notarized release.')
        return
    # No password/API key is accepted as an argument or written to the repository.
    reply=run('xcrun','notarytool','submit',original,'--keychain-profile',a.profile,'--wait','--output-format','json',capture_output=True,text=True)
    result=json.loads(reply.stdout)
    (root/'dist/notarization-result.json').write_text(json.dumps(result,indent=2))
    if result.get('status')!='Accepted':
        raise SystemExit('Apple did not accept this submission. See dist/notarization-result.json; no release package is marked verified.')
    run('xcrun','stapler','staple',app)
    run('xcrun','stapler','validate',app)
    run('codesign','--verify','--deep','--strict',app)
    run('spctl','--assess','--type','execute','--verbose',app)
    run(sys.executable,root/'scripts/package.py')
    release=root/'dist/Maomao-macOS-universal.zip';shutil.copyfile(original,release)
    digest=hashlib.sha256(release.read_bytes()).hexdigest()
    (root/'dist/SHA256SUMS').write_text(digest+'  '+release.name+'\n')
    print('Notarized universal ZIP: '+str(release))
    print('Independent-Mac acceptance is still required before claiming it passed.')

if __name__=='__main__':main()
