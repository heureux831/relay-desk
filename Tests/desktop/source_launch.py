"""Start the documented source entry point with an empty data directory."""
import os
import sqlite3
import subprocess
import sys
import tempfile
import time
from pathlib import Path

repo = Path(sys.argv[1]).resolve()
with tempfile.TemporaryDirectory(prefix="relay-source-") as tmp:
    state = Path(tmp) / "state"
    env = dict(os.environ, RELAY_DESK_DEV_DATA=str(state))
    process = subprocess.Popen([repo / "run.sh"], cwd=repo, env=env)
    try:
        deadline = time.monotonic() + 75
        database = state / "workspace.sqlite3"
        while time.monotonic() < deadline:
            if process.poll() is not None:
                raise RuntimeError(f"源码启动器退出，状态码 {process.returncode}")
            if database.exists():
                try:
                    with sqlite3.connect(database.as_uri() + "?mode=ro", uri=True, timeout=0.1) as connection:
                        if connection.execute("SELECT COUNT(*) FROM agents WHERE builtin=1").fetchone()[0] == 6:
                            break
                except sqlite3.OperationalError:
                    pass
            time.sleep(0.1)
        else:
            raise TimeoutError("原生应用未能从源码启动")
        print("PASS  源码启动入口初始化独立数据库与六个基础 Agent")
    finally:
        if process.poll() is None:
            process.terminate()
        process.wait(timeout=10)
