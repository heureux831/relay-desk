import Darwin
import Foundation

struct Example {
    let adapter: String
    let readOption: String
    let editOption: String
    let resumeFlag: String
    let events: [Record]
    let errorEvent: Record
    var read = "read"
    var edit = "edit"
}
let session = "846fe441-2b4d-4ba8-8baf-e93720cbf5a4"
let samples = [
    Example(adapter: "cursor", readOption: "ask", editOption: "--print", resumeFlag: "--resume",
            events: [["type":"system","subtype":"init","session_id":session],
                     ["type":"tool_call","subtype":"started","tool_call":["readToolCall":["args":["path":"README.md"]]]],
                     ["type":"assistant","message":["content":[["type":"text","text":"Hello 你好"]]]],
                     ["type":"result","subtype":"success","result":"Hello 你好"]],
            errorEvent: ["type":"result","is_error":true,"result":"offline"], edit:"agent"),
    Example(adapter: "copilot", readOption: "--available-tools=view,glob,grep", editOption: "--allow-tool=read,write", resumeFlag: "--resume",
            events: [["type":"session.resume","data":["eventCount":15]], ["type":"tool.execution_start","data":["toolName":"view"]],
                     ["type":"assistant.message_delta","data":["deltaContent":"Hello "]],
                     ["type":"assistant.message","agentId":"child","data":["content":"nested"]],
                     ["type":"assistant.message","data":["content":"Hello 你好"]],
                     ["type":"model.call_final_result","data":["isByok":true,"result":"success"] as Record],
                     ["type":"result","exitCode":0,"sessionId":session,"usage":["premiumRequests":0]]],
            errorEvent: ["type":"session.error","data":["message":"offline"]]),
    Example(adapter: "opencode", readOption: "plan", editOption: "build", resumeFlag: "--session",
            events: [["type":"step_start","sessionID":session],
                     ["type":"tool_use","sessionID":session,"part":["tool":"read","state":["status":"completed"]]],
                     ["type":"text","sessionID":session,"part":["id":"part_1","type":"text","text":"Hello "]],
                     ["type":"text","sessionID":session,"part":["id":"part_1","type":"text","text":"你好"]], ["type":"step_finish"]],
            errorEvent: ["type":"error","error":["name":"APIError","data":["message":"offline"]]], read:"plan", edit:"build"),
    Example(adapter: "gemini", readOption: "plan", editOption: "auto_edit", resumeFlag: "--resume",
            events: [["type":"init","session_id":session], ["type":"message","role":"user","content":"ignore me"],
                     ["type":"tool_use","tool_name":"read_file"],
                     ["type":"message","role":"assistant","content":"Hello ","delta":true],
                     ["type":"message","role":"assistant","content":"你好","delta":true],
                     ["type":"result","status":"success"]],
            errorEvent: ["type":"result","status":"error","error":["message":"offline"]], read: "plan"),
    Example(adapter: "codex", readOption: "read-only", editOption: "workspace-write", resumeFlag: "resume",
            events: [["type":"thread.started","thread_id":session],
                     ["type":"item.completed","item":["type":"command_execution","command":"read file"]],
                     ["type":"item.completed","item":["type":"agent_message","text":"Hello 你好"]]],
            errorEvent: ["type":"turn.failed","error":["message":"offline"]]),
    Example(adapter: "claude", readOption: "Read,Glob,Grep", editOption: "Read,Glob,Grep,Edit,Write", resumeFlag: "--resume",
            events: [["type":"system","session_id":session],
                     ["type":"assistant","message":["content":[["type":"tool_use","name":"Read"]]]],
                     ["type":"stream_event","event":["type":"content_block_delta","delta":["type":"text_delta","text":"Hello "]]],
                     ["type":"assistant","message":["content":[["type":"text","text":"Hello 你好"]]]],
                     ["type":"result","result":"Hello 你好"]],
            errorEvent: ["type":"result","is_error":true,"result":"offline"])
]

var copilotStart = RunTranscript(adapter:"copilot")
copilotStart.receive(try encoded(["type":"session.start","data":["sessionId":session]] as Record))
precondition(copilotStart.session == session)

for (adapter,event) in [("codex", ["type":"turn.failed","error":[:]] as Record),
                        ("gemini", ["type":"result","status":"error","error":["message":""]] as Record)] {
    var transcript = RunTranscript(adapter:adapter)
    transcript.receive(try encoded(event))
    guard !transcript.failure.isEmpty else { print("FAIL \(adapter) 终态错误缺少说明时仍需标记失败"); exit(1) }
}

signal(SIGPIPE, SIG_IGN)
let files = FileManager.default
let root = files.temporaryDirectory.appendingPathComponent("relay-adapter-" + identifier())
try files.createDirectory(at: root, withIntermediateDirectories: true)
defer { try? files.removeItem(at: root) }
let cli = root.appendingPathComponent("test-cli")
try """
#!/bin/sh
printf '%s\\n' "$@" > arguments
printf '%s' "$PATH" > child-path
cat > input
cat events
""".write(to: cli, atomically: true, encoding: .utf8)
try files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: cli.path)

for example in samples {
    let record: Record = ["adapter":example.adapter, "executable":cli.path, "model":"test-model"]
    let first = try LaunchPlan(profile: record, permission: example.read, session: "")
    let next = try LaunchPlan(profile: record, permission: example.edit, session: session)
    precondition(first.arguments.contains(example.readOption) && !first.arguments.contains(session))
    precondition(next.arguments.contains(example.editOption) && next.arguments.contains(example.resumeFlag) && next.arguments.contains(session))
    let extra = ["/tmp/前端 with spaces","/tmp/文档"]
    let scoped = try LaunchPlan(profile:record,permission:example.edit,session:session,additionalFolders:extra)
    let option = example.adapter == "gemini" ? "--include-directories" : "--add-dir"
    if Adapter(rawValue:example.adapter)!.multipleFolders {
        let roots = scoped.arguments.indices.filter { scoped.arguments[$0] == option }.map { scoped.arguments[$0 + 1] }
        precondition(roots == extra)
    } else { precondition(!scoped.arguments.contains(extra[0])) }
    if example.adapter == "codex" {
        let readOnly = try LaunchPlan(profile:record,permission:"read",session:"",additionalFolders:extra)
        precondition(readOnly.arguments.contains("read-only") && !readOnly.arguments.contains("--add-dir"))
    }
    for plan in [first,next] {
        let flag = plan.arguments.firstIndex(of:"--model")!
        precondition(plan.arguments[flag + 1] == "test-model")
    }
    if example.adapter == "gemini" {
        precondition(!first.arguments.contains("--skip-trust") && !next.arguments.contains("--skip-trust"))
        for (permission, mode) in [("trust-plan", "plan"), ("trust-edit", "auto_edit")] {
            let trusted = try LaunchPlan(profile: record, permission: permission, session: "")
            precondition(trusted.arguments.contains("--skip-trust") && trusted.arguments.contains(mode))
        }
    }
    if example.adapter == "cursor" {
        let planning = try LaunchPlan(profile: record, permission: "plan", session: "")
        precondition(planning.arguments.contains("plan") && !next.arguments.contains("--mode") && !next.arguments.contains("--force"))
    }
    let lines = try example.events.map(encoded)
    var stream = RunTranscript(adapter: example.adapter)
    lines.forEach { stream.receive($0) }
    precondition(stream.text == "Hello 你好" && stream.session == session && !stream.activity.isEmpty)
    stream.receive(try encoded(example.errorEvent))
    precondition(stream.failure == "offline")
    print("PASS  unit · \(example.adapter) 权限、模型、续聊和事件协议")

    try (lines.joined(separator: "\n") + "\n").write(to: root.appendingPathComponent("events"), atomically: true, encoding: .utf8)
    let run = AgentRun(adapter: example.adapter)
    var status: Int32?
    run.finished = { status = $0 }
    let prompt = "多行\n--literal x ' \" $value"
    try run.start(first, directory: root, prompt: prompt)
    let deadline = Date().addingTimeInterval(6)
    while status == nil && Date() < deadline { _ = RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.02)) }
    let received = try String(contentsOf: root.appendingPathComponent("input"), encoding: .utf8)
    let args = try String(contentsOf: root.appendingPathComponent("arguments"), encoding: .utf8)
    let childPath = try String(contentsOf: root.appendingPathComponent("child-path"), encoding: .utf8)
    precondition(childPath.components(separatedBy: ":").contains(cli.deletingLastPathComponent().path))
    precondition(status == 0 && run.transcript.text == "Hello 你好")
    precondition(received == prompt && args.components(separatedBy: .newlines).contains(example.readOption))
    print("PASS  integration · \(example.adapter) 真实子进程与 JSONL 测试替身")
}
