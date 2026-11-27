#!/usr/bin/env python3
"""Read-only release hygiene check; complements review, never proves absence of every secret."""
from pathlib import Path
import re,sys
root=Path(__file__).resolve().parents[1];issues=[];count=0
excluded={'.git','.build','dist','__pycache__'}
for p in root.rglob('*'):
 rel=p.relative_to(root)
 if any(v in excluded for v in rel.parts) or not p.is_file():continue
 count+=1
 if p.is_symlink():issues.append(str(rel)+': symbolic link not allowed')
 if p.name in {'mail.json','todos.json','weather.json','calendar-sync.json','signing.json','automation-ids.json'} or p.suffix in {'.p12','.pfx','.key','.log'} or any(v=='Data' or v.endswith('.app') for v in rel.parts):issues.append(str(rel)+': runtime/private artifact')
 raw=p.read_bytes()
 # File suffixes are not enough: scan binary resources as well.
 patterns=[b'/'+rb'Users/[^\s/]+/',rb'[A-Za-z0-9._%+-]+@my\.cityu\.edu\.hk',rb'-----BEGIN (?:RSA |EC |OPENSSH )?PRIVATE KEY-----']
 if any(re.search(pattern,raw) for pattern in patterns):issues.append(str(rel)+': author-specific path/account/key marker')
 if p.suffix=='.png':
  pos=8
  while pos+12<=len(raw):
   n=int.from_bytes(raw[pos:pos+4],'big');kind=raw[pos+4:pos+8]
   if kind in {b'tEXt',b'iTXt',b'zTXt',b'eXIf'}:issues.append(str(rel)+': PNG textual/EXIF metadata')
   pos+=12+n
if issues:
 print('\n'.join(issues));sys.exit(1)
print(f'PASS: {count} public files checked; no author-specific identifiers, private runtime artifacts or PNG textual metadata found.')
