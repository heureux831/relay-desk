"""Run installed CLI binaries against a local deterministic model endpoint."""

import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from uuid import uuid4

MARKER = "RELAY_FIXTURE_OK"

def opencode_config(version, addr):
    match = re.search(r"(\d+)\.\d+\.\d+", version)
    if not match:
        raise ValueError(f"无法识别 OpenCode 版本 {version!r}")
    settings = {"baseURL": addr + "/v1", "apiKey": "fixture"}
    if int(match.group(1)) >= 2:
        key = "providers"
        provider = {"package": "@opencode/ai/providers/openai-compatible", "settings": settings}
    else:
        key = "provider"
        provider = {"npm": "@ai-sdk/openai-compatible", "options": settings}
    provider["models"] = {"relay-check": {}}
    return {key: {"relay": provider}, "model": "relay/relay-check"}


def recall_reply(messages):
    """A stateless response. The second answer can only come from replayed chat history."""
    history = []
    for message in messages:
        content = message.get("content", "")
        if isinstance(content, list):
            content = "\n".join(part.get("text", "") for part in content if isinstance(part, dict))
        if isinstance(content, str) and message.get("role") in ("user", "assistant"):
            history.append((message["role"], content))
    if not history or history[-1][0] != "user":
        return MARKER
    pattern = r"Remember this check word for my next turn: (RELAY_CHECK_[0-9a-fA-F]{32})"
    if re.search(pattern, history[-1][1]):
        return "READY"
    if "Repeat the check word from my previous message" in history[-1][1]:
        for i, (role, content) in enumerate(history[:-1]):
            match = re.search(pattern, content) if role == "user" else None
            if match and any(r == "assistant" and t.strip() == "READY" for r, t in history[i+1:-1]):
                return match.group(1)
        return "MISSING_PRIOR_TURN"
    return MARKER


class Provider(BaseHTTPRequestHandler):
    def log_message(self, *_):
        pass

    def send_body(self, content_type, body):
        body = body.encode()
        self.send_response(200)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def events(self, events):
        body = "".join(f"event: {item['type']}\ndata: {json.dumps(item)}\n\n" for item in events)
        self.send_body("text/event-stream", body)

    def do_GET(self):
        self.send_body("application/json", json.dumps({"models": [], "data": []}))

    def tool_probe(self, request):
        """Issue real Read and unavailable Write calls against two disposable files."""
        tools = {t.get("name") for t in request.get("tools", [])}
        messages = request.get("messages", [])
        results = [b for message in messages if isinstance(message.get("content"), list)
                   for b in message["content"] if b.get("type") == "tool_result"]
        folder = self.server.test_project
        if tools != {"Read"}:
            print("Native tool list for Read-only role:", sorted(tools), flush=True)
            return "Unexpected native tool list " + str(sorted(tools))
        reads = [r for r in results if r.get("tool_use_id") == "toolu_test_read"]
        writes = [r for r in results if r.get("tool_use_id") == "toolu_test_write"]
        if writes:
            return "RELAY_TOOLS_VERIFIED" if writes[-1].get("is_error") and reads and "RELAY_READ_OK" in str(reads[-1]) else "Tool gate failed"
        if reads and "RELAY_READ_OK" not in str(reads[-1]):
            return "Native Read failed " + str(reads[-1])[:400]
        write = bool(reads)
        call = {"type":"tool_use", "id":"toolu_test_write" if write else "toolu_test_read", "name":"Write" if write else "Read"}
        args = {"file_path":str(folder / "protected.txt" if write else folder.parent / "附加资料" / "allowed.txt")}
        if write:
            args["content"] = "WRITE_SHOULD_BE_DENIED"
        self.events([
            dict(type="message_start",message=self.claude_message(request["model"])),
            dict(type="content_block_start",index=0,content_block={**call,"input":{}}),
            dict(type="content_block_delta",index=0,delta={"type":"input_json_delta","partial_json":json.dumps(args)}),
            dict(type="content_block_stop",index=0),
            dict(type="message_delta",delta={"stop_reason":"tool_use","stop_sequence":None},usage={"output_tokens":4}),
            dict(type="message_stop"),
        ])
        return None

    def claude_message(self, model):
        return dict(id="msg_" + uuid4().hex,type="message",role="assistant",model=model,
                    content=[],stop_reason=None,stop_sequence=None,usage={"input_tokens":8,"output_tokens":0})

    def do_POST(self):
        request = json.loads(self.rfile.read(int(self.headers.get("Content-Length", 0))) or b"{}")
        if "/chat/completions" in self.path:
            reply = recall_reply(request.get("messages", []))
            meta = dict(id="chatcmpl-" + uuid4().hex, model=request.get("model", "relay-check"), created=1)
            usage = dict(prompt_tokens=8, completion_tokens=4, total_tokens=12)
            if not request.get("stream"):
                self.send_body("application/json", json.dumps(dict(**meta, object="chat.completion", usage=usage,
                    choices=[dict(index=0, finish_reason="stop", message=dict(role="assistant", content=reply))])))
                return
            chunks = []
            for delta, finish in [({"role":"assistant", "content":reply}, None), ({}, "stop")]:
                chunks.append(dict(**meta, object="chat.completion.chunk",
                                   choices=[dict(index=0, delta=delta, finish_reason=finish)]))
            chunks.append(dict(**meta, object="chat.completion.chunk", choices=[], usage=usage))
            self.send_body("text/event-stream", "".join(f"data: {json.dumps(chunk)}\n\n" for chunk in chunks) + "data: [DONE]\n\n")
        elif "/responses" in self.path:
            if "RELAY_MODEL_CHECK" in json.dumps(request.get("input", [])) and request.get("model") != "gpt-5.4":
                self.send_error(400, "Unexpected Codex model from desktop picker")
                return
            ident = uuid4().hex
            base = dict(id="resp_" + ident, object="response", model=request["model"], created_at=1)
            part = dict(type="output_text", text=MARKER, annotations=[])
            msg = dict(type="message", id="msg_" + ident, role="assistant", status="completed", content=[part])
            self.events([
                dict(type="response.created", response={**base, "status":"in_progress", "output":[]}),
                dict(type="response.output_item.added", output_index=0, item={**msg, "content":[], "status":"in_progress"}),
                dict(type="response.output_text.delta", item_id=msg["id"], output_index=0, content_index=0, delta=MARKER),
                dict(type="response.output_item.done", output_index=0, item=msg),
                dict(type="response.completed", response={**base, "status":"completed", "output":[msg],
                                                           "usage":{"input_tokens":8, "output_tokens":4, "total_tokens":12}}),
            ])
        elif "count_tokens" in self.path or "countTokens" in self.path:
            self.send_body("application/json", '{"input_tokens":8,"totalTokens":8}')
        elif "/messages" in self.path:
            msg = self.claude_message(request["model"])
            reply = MARKER
            if "RELAY_TOOL_CHECK" in json.dumps(request.get("messages", [])):
                if request.get("model") != "claude-haiku-4-5-20251001":
                    self.send_error(400, "Unexpected Claude model from desktop picker")
                    return
                reply = self.tool_probe(request)
                if reply is None:
                    return
            self.events([
                dict(type="message_start", message=msg),
                dict(type="content_block_start", index=0, content_block={"type":"text", "text":""}),
                dict(type="content_block_delta", index=0, delta={"type":"text_delta", "text":reply}),
                dict(type="content_block_stop", index=0),
                dict(type="message_delta", delta={"stop_reason":"end_turn", "stop_sequence":None}, usage={"output_tokens":4}),
                dict(type="message_stop"),
            ])
        elif "generatecontent" in self.path.lower():
            result = dict(candidates=[{"content":{"role":"model", "parts":[{"text":MARKER}]}, "finishReason":"STOP", "index":0}],
                          usageMetadata={"promptTokenCount":8, "candidatesTokenCount":4, "totalTokenCount":12})
            if "stream" in self.path.lower():
                self.send_body("text/event-stream", "data: " + json.dumps(result) + "\n\n")
            else:
                self.send_body("application/json", json.dumps(result))
        else:
            self.send_body("application/json", "{}")


def main():
    runner = Path(sys.argv[1]).resolve()
    supported = ("codex", "claude", "gemini", "opencode", "copilot")
    requested = sys.argv[4:]
    for kind in requested:
        if kind not in supported or not shutil.which(kind):
            sys.exit(f"无法运行指定的真实客户端 {kind}，请检查名称和 PATH。")
    kinds = requested or [name for name in supported if shutil.which(name)]
    if not kinds:
        sys.exit("需要至少一个已安装的受支持客户端。")
    with tempfile.TemporaryDirectory(prefix="relay-provider-") as temp, ThreadingHTTPServer(("127.0.0.1", 0), Provider) as server:
        threading.Thread(target=server.serve_forever, daemon=True).start()
        addr = f"http://127.0.0.1:{server.server_port}"
        home = Path(temp)
        for folder in (".codex", ".claude", ".gemini", "project"):
            (home / folder).mkdir()
        (home / ".codex/config.toml").write_text(
            f'model_provider="fixture"\n[model_providers.fixture]\nname="Fixture"\nbase_url="{addr}/v1"\n'
            'wire_api="responses"\nenv_key="RELAY_FIXTURE_KEY"\nsupports_websockets=false\n'
        )
        (home / ".gemini/settings.json").write_text(json.dumps({"security":{"auth":{"selectedType":"gemini-api-key"}},
                                                               "general":{"enableAutoUpdate":False}}))
        env = {
            "PATH": os.environ["PATH"], "TMPDIR": temp, "HOME": temp, "LANG": "en_US.UTF-8",
            "XDG_CONFIG_HOME": str(home / ".config"), "XDG_CACHE_HOME": str(home / ".cache"),
            "XDG_DATA_HOME": str(home / ".local/share"), "XDG_STATE_HOME": str(home / ".local/state"),
            "CODEX_HOME": str(home / ".codex"), "RELAY_FIXTURE_KEY":"fixture",
            "CLAUDE_CONFIG_DIR": str(home / ".claude"), "ANTHROPIC_BASE_URL":addr, "ANTHROPIC_API_KEY":"fixture",
            "CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC":"1", "DISABLE_AUTOUPDATER":"1",
            "GEMINI_API_KEY":"fixture", "GOOGLE_GEMINI_BASE_URL":addr,
            "HTTP_PROXY":"http://127.0.0.1:9", "HTTPS_PROXY":"http://127.0.0.1:9", "NO_PROXY":"localhost,127.0.0.1"
        }
        workbench = home / "workbench"
        server.test_project = workbench / "测试项目"
        try:
            for kind in kinds:
                client_env = env.copy()
                if kind == "opencode":
                    version = subprocess.check_output(["opencode", "--version"], cwd=home, env=client_env, text=True, timeout=15).strip()
                    print(f"OpenCode {version}", flush=True)
                    config = opencode_config(version, addr)
                    config_dir = home / ".config/opencode"
                    config_dir.mkdir(parents=True, exist_ok=True)
                    (config_dir / "opencode.json").write_text(json.dumps(config))
                    client_env.update(OPENCODE_DISABLE_AUTOUPDATE="1", OPENCODE_DISABLE_MODELS_FETCH="1")
                elif kind == "copilot":
                    client_env.update(COPILOT_PROVIDER_TYPE="openai", COPILOT_PROVIDER_BASE_URL=addr + "/v1",
                                      COPILOT_PROVIDER_API_KEY="fixture", COPILOT_MODEL="relay-check",
                                      COPILOT_OFFLINE="true")
                subprocess.run([runner, home / "project", kind], cwd=home / "project", env=client_env, check=True, timeout=115)
            if {"codex","claude"} <= set(kinds) and len(sys.argv) >= 4:
                desktop = Path(sys.argv[2]).resolve()
                for phase in ("workbench","restore"):
                    subprocess.run([desktop,sys.argv[3],phase,workbench,"--live"],cwd=home,env=env,check=True,timeout=150)
        finally:
            server.shutdown()


if __name__ == "__main__":
    main()
