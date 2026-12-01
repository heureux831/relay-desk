"""Exercise two independently launched WebKit hosts with one disposable database."""
import subprocess
import sys
import tempfile
from pathlib import Path

with tempfile.TemporaryDirectory(prefix="relay-workbench-") as directory:
    for phase in ("workbench", "restore"):
        subprocess.run([Path(sys.argv[1]).resolve(), sys.argv[2], phase, directory], check=True, timeout=90)
