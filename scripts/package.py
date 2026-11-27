#!/usr/bin/env python3
import pathlib,subprocess,hashlib
r=pathlib.Path(__file__).resolve().parents[1];app=r/'dist/毛毛.app'
if not app.exists():raise SystemExit('Run scripts/build.py first')
out=r/'dist/Maomao-macOS.zip';subprocess.run(['ditto','-c','-k','--sequesterRsrc','--keepParent',str(app),str(out)],check=True)
(r/'dist/SHA256SUMS').write_text(hashlib.sha256(out.read_bytes()).hexdigest()+'  '+out.name+'\n')
print(out)
