import Darwin
import Foundation

// Invoked by local_provider.py with disposable CLI configuration and loopback endpoints.
signal(SIGPIPE, SIG_IGN)
let cwd = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let extra = cwd.deletingLastPathComponent().appendingPathComponent("附加资料")
try FileManager.default.createDirectory(at:extra,withIntermediateDirectories:true)
for kind in CommandLine.arguments.dropFirst(2) {
    let modes = ["gemini":"trust-plan", "codex":"edit", "opencode":"plan"]
    let models = ["codex":"gpt-5", "claude":"sonnet", "gemini":"gemini-2.5-flash",
                  "opencode":"relay/relay-check", "copilot":"relay-check"]
    let provider: Record = ["adapter":kind, "executable":kind, "model":models[kind] ?? ""]
    let recall = ["opencode", "copilot"].contains(kind)
    let word = "RELAY_CHECK_" + UUID().uuidString.replacingOccurrences(of:"-",with:"")
    var session = ""
    for turn in 1...2 {
        let plan = try LaunchPlan(profile:provider, permission:modes[kind] ?? "read", session:session, additionalFolders:[extra.path])
        let run = AgentRun(adapter: kind)
        var status: Int32?
        run.finished = { status = $0 }
        let prompt: String, expected: String
        if recall {
            prompt = turn == 1 ? "Remember this check word for my next turn: \(word). Reply only READY. Do not use tools."
                               : "Repeat the check word from my previous message. Reply only with the word. Do not use tools."
            expected = turn == 1 ? "READY" : word
        } else {
            prompt = "Return the local test marker. Turn \(turn)."
            expected = "RELAY_FIXTURE_OK"
        }
        try run.start(plan, directory:cwd, prompt:prompt)
        let deadline = Date().addingTimeInterval(50)
        while status == nil && Date() < deadline { _ = RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.03)) }
        let reply = run.transcript.text.trimmingCharacters(in:.whitespacesAndNewlines)
        guard status == 0, run.transcript.failure.isEmpty, !run.transcript.session.isEmpty,
              recall ? reply == expected : reply.contains(expected) else {
            if status == nil { run.stop(immediately: true) }
            let error = [run.transcript.failure, run.transcript.diagnostic, run.stderr, String(run.transcript.text.prefix(300))]
                .filter { !$0.isEmpty }.joined(separator: "\n")
            FileHandle.standardError.write(Data("FAIL \(kind) turn \(turn), exit \(String(describing: status))\n\(error.suffix(2200))\n".utf8))
            exit(1)
        }
        let usage = run.transcript.meter.values
        if kind == "copilot" {
            // BYOK prompt mode may report only elapsed time and premium requests.
            for (key, expected) in ["inputTokens": 8.0, "outputTokens": 4.0] {
                if let value = usage[key], value != expected {
                    throw DeskError("Copilot 报告的 \(key) 与本机模型响应不一致。")
                }
            }
        } else if usage["inputTokens"] == nil || usage["outputTokens"] == nil {
            throw DeskError("\(kind) 没有记录本机模型服务返回的用量")
        }
        if turn == 2 && run.transcript.session != session {
            throw DeskError("\(kind) 续聊返回了不同的会话 ID。")
        }
        session = run.transcript.session
    }
    print("PASS  installed CLI · \(kind) · 首轮与原生续聊")
}
