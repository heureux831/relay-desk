import Darwin
import Foundation

// Invoked by local_provider.py with disposable CLI configuration and loopback endpoints.
signal(SIGPIPE, SIG_IGN)
let cwd = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let extra = cwd.deletingLastPathComponent().appendingPathComponent("附加资料")
try FileManager.default.createDirectory(at:extra,withIntermediateDirectories:true)
for kind in CommandLine.arguments.dropFirst(2) {
    let mode = kind == "gemini" ? "trust-plan" : kind == "codex" ? "edit" : "read"
    let models = ["codex":"gpt-5", "claude":"sonnet", "gemini":"gemini-2.5-flash"]
    let provider: Record = ["adapter":kind, "executable":kind, "model":models[kind] ?? ""]
    var session = ""
    for turn in 1...2 {
        let plan = try LaunchPlan(profile: provider, permission: mode, session: session, additionalFolders:[extra.path])
        let run = AgentRun(adapter: kind)
        var status: Int32?
        run.finished = { status = $0 }
        try run.start(plan, directory: cwd, prompt: "Return the local test marker. Turn \(turn).")
        let deadline = Date().addingTimeInterval(35)
        while status == nil && Date() < deadline { _ = RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.03)) }
        guard status == 0, run.transcript.text.contains("RELAY_FIXTURE_OK"), !run.transcript.session.isEmpty else {
            if status == nil { run.stop(immediately: true) }
            let error = [run.transcript.failure, run.transcript.diagnostic, run.stderr, String(run.transcript.text.prefix(300))]
                .filter { !$0.isEmpty }.joined(separator: "\n")
            FileHandle.standardError.write(Data("FAIL \(kind) turn \(turn), exit \(String(describing: status))\n\(error.suffix(2200))\n".utf8))
            exit(1)
        }
        guard run.transcript.meter.values["inputTokens"] != nil, run.transcript.meter.values["outputTokens"] != nil else {
            throw DeskError("\(kind) 没有记录本机模型服务返回的用量")
        }
        if turn == 2 { precondition(run.transcript.session == session) }
        session = run.transcript.session
    }
    print("PASS  installed CLI · \(kind) · 首轮与原生续聊")
}
