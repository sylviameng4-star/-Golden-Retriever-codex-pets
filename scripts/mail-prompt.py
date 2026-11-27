#!/usr/bin/env python3
"""Generate a private per-user Codex automation prompt outside the source tree."""
from pathlib import Path
import plistlib,zoneinfo
prefs=Path.home()/'Library/Preferences/io.maomao.companion.plist'
c=plistlib.loads(prefs.read_bytes()) if prefs.exists() else {}
email=input('Outlook email ['+c.get('mailAccount','')+']: ').strip() or c.get('mailAccount','')
if not email or '@' not in email:raise SystemExit('Enter your own valid Outlook account email, never a password.')
zone=input('Time zone ['+c.get('timeZone','Asia/Hong_Kong')+']: ').strip() or c.get('timeZone','Asia/Hong_Kong');zoneinfo.ZoneInfo(zone)
data=Path.home()/'Library/Application Support/Maomao/Data';data.mkdir(parents=True,exist_ok=True,mode=0o700)
template=(Path(__file__).resolve().parents[1]/'docs/MAIL_AUTOMATION_TEMPLATE.txt').read_text()
text=template.replace('{{EMAIL}}',email).replace('{{TIMEZONE}}',zone).replace('{{DATA_DIRECTORY}}',str(data))
out=data.parent/'mail-automation-prompt.txt';out.write_text(text);out.chmod(0o600)
print('Paste the content of this private file into your own daily 18:00 Codex automation: '+str(out))
