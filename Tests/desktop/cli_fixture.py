#!/usr/bin/python3
"""Deterministic CLI protocol peer for machines without installed providers."""
import json
import sys
from pathlib import Path
from uuid import uuid4

def emit(**event):
    print(json.dumps(event), flush=True)

sys.stdin.read()
if "--print" in sys.argv:
    assert sys.argv[sys.argv.index("--model") + 1] == "claude-haiku-4-5-20251001"
    tools = sys.argv[sys.argv.index("--tools") + 1].split(",")
    assert tools == ["Read"]
    assert "后端开发" in sys.argv[sys.argv.index("--append-system-prompt") + 1]
    assert (Path(sys.argv[sys.argv.index("--add-dir") + 1]) / "allowed.txt").read_text() == "RELAY_READ_OK"
    emit(type="system", session_id=str(uuid4()))
    emit(type="assistant", message={"content":[{"type":"tool_use","name":"Read","input":{"file_path":"allowed.txt"}}]})
    emit(type="result", subtype="success", result="RELAY_TOOLS_VERIFIED",
         usage={"input_tokens":8,"output_tokens":4,"cache_read_input_tokens":2,"cache_creation_input_tokens":0})
else:
    assert sys.argv[sys.argv.index("--model") + 1] == "gpt-5.4"
    emit(type="thread.started", thread_id=str(uuid4()))
    emit(type="item.completed", item={"type":"agent_message","text":"RELAY_FIXTURE_OK"})
    emit(type="turn.completed", usage={"input_tokens":8,"output_tokens":4,"cached_input_tokens":0})
