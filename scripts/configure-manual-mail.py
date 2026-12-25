#!/usr/bin/env python3
"""Configure the local Codex session used by the manual refresh button."""
from pathlib import Path
import json
import os
import shutil
import tempfile

executable = shutil.which("codex") or input("Codex CLI executable path: ").strip()
executable = str(Path(executable).expanduser().resolve())
if not os.path.isfile(executable) or not os.access(executable, os.X_OK):
    raise SystemExit("Codex CLI executable was not found.")
thread = input("Codex session UUID or exact session name: ").strip()
if not thread:
    raise SystemExit("A session UUID or exact name is required.")
directory = Path.home() / "Library/Application Support/Maomao/Data"
directory.mkdir(parents=True, exist_ok=True, mode=0o700)
fd, temporary = tempfile.mkstemp(dir=directory)
try:
    with os.fdopen(fd, "w") as stream:
        json.dump({"executable": executable, "threadID": thread}, stream, ensure_ascii=False)
    os.replace(temporary, directory / "manual-mail-config.json")
finally:
    if os.path.exists(temporary):
        os.unlink(temporary)
print("Manual refresh configured. Set your email in Maomao's settings and use the refresh button.")
