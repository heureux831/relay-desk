import Darwin
import Foundation

enum Adapter: String, CaseIterable {
    case codex, claude, gemini, opencode, copilot, cursor, stdio

    init(profile: Record) throws {
        guard let adapter = Self(rawValue:profile.string("adapter")) else {
            throw DeskError("当前版本不支持此编程工具的协议。请选择其他编程工具。")
        }
        self = adapter
    }

    var name: String {
        switch self {
        case .codex: return "Codex"
        case .claude: return "Claude Code"
        case .gemini: return "Gemini CLI"
        case .opencode: return "OpenCode"
        case .copilot: return "GitHub Copilot CLI"
        case .cursor: return "Cursor Agent"
        case .stdio: return "标准输入 / 输出"
        }
    }
    var executable: String { self == .cursor ? "cursor-agent" : rawValue }
    var modes: [[String: String]] {
        let choices: [(String, String, String)]
        switch self {
        case .codex: choices = [("read","只读","Codex 只读沙箱"), ("edit","允许编辑","Codex 工作区写入沙箱")]
        case .claude: choices = [("read","只读","仅开放读取和搜索工具"), ("edit","允许编辑","开放读取、编辑和写入工具")]
        case .gemini:
            choices = [("plan","计划模式","使用本机已信任目录的 plan 模式"), ("edit","允许编辑","使用本机已信任目录的 auto_edit 模式"),
                       ("trust-plan","信任目录 · 计划","为本次 CLI 进程信任工作目录并加载其配置，使用 plan 模式"),
                       ("trust-edit","信任目录 · 编辑","为本次 CLI 进程信任工作目录并加载其配置，使用 auto_edit 模式")]
        case .opencode: choices = [("plan","计划模式","使用 OpenCode 的 plan agent 和本机权限规则"), ("build","构建模式","使用 OpenCode 的 build agent 和本机权限规则")]
        case .copilot: choices = [("read","只读","仅开放查看和搜索工具"), ("edit","允许编辑","增加创建和编辑文件的工具")]
        case .cursor: choices = [("read","只读","Cursor Ask 模式"), ("plan","计划模式","Cursor Plan 模式"),
                                 ("agent","Agent 模式","使用 Cursor 的默认工具和本机审批规则")]
        case .stdio: choices = [("own","CLI 自管","由自定义命令管理文件和工具权限")]
        }
        return choices.map { ["id": $0.0, "name": $0.1, "detail": $0.2] }
    }
    func toolNames(_ mode: String) -> [String]? {
        switch self {
        case .claude: return ["Read","Glob","Grep"] + (mode == "edit" ? ["Edit","Write"] : [])
        case .copilot: return ["view","glob","grep"] + (mode == "edit" ? ["edit","create","apply_patch"] : [])
        default: return nil
        }
    }

    func validatedTools(_ requested: [String]?, mode: String) throws -> [String]? {
        try LaunchPlan.validate(adapter: rawValue, permission: mode)
        guard let requested else { return toolNames(mode) }
        guard let supported = toolNames(mode) else { throw DeskError("此编程工具仅支持原生权限方案，无法指定工具白名单。") }
        guard Set(requested).isSubset(of: Set(supported)) else { throw DeskError("工具不在当前模式的可用范围内。") }
        if self == .copilot && requested.isEmpty {
            throw DeskError("Copilot 至少需要选择一个工具。")
        }
        return supported.filter { requested.contains($0) }
    }
    var multipleFolders: Bool { [.codex, .claude, .gemini, .copilot].contains(self) }

    var record: Record {
        var tools: [String: [String]] = [:]
        for mode in modes.compactMap({ $0["id"] }) { tools[mode] = toolNames(mode) }
        return ["id": rawValue, "name": name, "modes": modes, "toolOptions": tools, "multipleFolders": multipleFolders]
    }
}

struct LaunchPlan {
    let executable: URL
    let arguments: [String]
    let adapter: String
    let priorSession: String

    static var environment: [String: String] {
        var env = ProcessInfo.processInfo.environment
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let extra = ["\(home)/.local/bin", "\(home)/.volta/bin", "\(home)/.npm-global/bin", "\(home)/.opencode/bin", "\(home)/.bun/bin",
                     "/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin"]
        env["PATH"] = ((env["PATH"] ?? "").components(separatedBy: ":") + extra)
            .filter { $0.hasPrefix("/") }.joined(separator: ":")
        env.removeValue(forKey: "CLAUDECODE")
        return env
    }

    static func locate(_ command: String) -> URL? {
        let path = (command as NSString).expandingTildeInPath
        let candidates: [String]
        if path.hasPrefix("/") { candidates = [path] }
        else if path.contains("/") || path.isEmpty { return nil }
        else { candidates = (environment["PATH"] ?? "").components(separatedBy: ":").map { "\($0)/\(path)" } }
        for path in candidates {
            var directory: ObjCBool = false
            if FileManager.default.fileExists(atPath: path, isDirectory: &directory), !directory.boolValue,
               FileManager.default.isExecutableFile(atPath: path) { return URL(fileURLWithPath: path) }
        }
        return nil
    }

    static func validate(adapter: String, permission: String) throws {
        guard Adapter(rawValue: adapter)?.modes.contains(where: { $0["id"] == permission }) == true else {
            throw DeskError("当前编程工具不支持所选权限方案。")
        }
    }

    init(profile: Record, permission: String, session: String, tools requestedTools: [String]? = nil, role: String = "", additionalFolders: [String] = []) throws {
        adapter = profile.string("adapter")
        priorSession = session
        let kind = try Adapter(profile:profile)
        let effectiveTools = try kind.validatedTools(requestedTools, mode: permission)
        guard let url = Self.locate(profile.string("executable")) else {
            throw DeskError("找不到可执行文件 \(profile.string("executable"))。请在编程工具设置中填写命令或绝对路径。")
        }
        executable = url
        let model = profile.string("model")
        var args: [String] = []
        switch adapter {
        case "codex":
            args = ["-a", "never", "exec", "--json", "--skip-git-repo-check",
                    "--sandbox", permission == "read" ? "read-only" : "workspace-write"]
            // --add-dir grants write access. Read-only turns receive paths in the prompt under the existing sandbox.
            if permission == "edit" { args += additionalFolders.flatMap { ["--add-dir",$0] } }
            if !model.isEmpty { args += ["--model", model] }
            if !session.isEmpty { args += ["resume", session] }
            args.append("-")
        case "claude":
            // Headless Claude receives a bounded set of built-in tools. No approval dialog is needed.
            let tools = (effectiveTools ?? []).joined(separator: ",")
            args = ["--print", "--verbose", "--output-format", "stream-json", "--include-partial-messages",
                    "--permission-mode", permission == "read" ? "plan" : "acceptEdits", "--tools", tools,
                    "--strict-mcp-config", "--permission-prompts", "none"]
            args += additionalFolders.flatMap { ["--add-dir",$0] }
            if !role.isEmpty { args += ["--append-system-prompt", role] }
            if !model.isEmpty { args += ["--model", model] }
            if !session.isEmpty { args += ["--resume", session] }
        case "gemini":
            args = ["--output-format", "stream-json", "--approval-mode", permission.hasSuffix("plan") ? "plan" : "auto_edit",
                    "--prompt", "Respond to the user request provided on standard input."]
            guard !additionalFolders.contains(where: { $0.contains(",") }) else {
                throw DeskError("Gemini CLI 将逗号解析为目录分隔符，请移出含逗号的附加目录或切换编程工具。")
            }
            args += additionalFolders.flatMap { ["--include-directories",$0] }
            if permission.hasPrefix("trust-") { args.append("--skip-trust") }
            if !model.isEmpty { args += ["--model", model] }
            if !session.isEmpty { args += ["--resume", session] }
        case "opencode":
            args = ["run", "--format", "json", "--agent", permission]
            if !model.isEmpty { args += ["--model", model] }
            if !session.isEmpty { args += ["--session", session] }
        case "copilot":
            let available = (effectiveTools ?? []).joined(separator: ",")
            args = ["--output-format", "json", "--no-ask-user", "--available-tools=" + available,
                    "--allow-tool=" + (permission == "read" ? "read" : "read,write")]
            args += additionalFolders.flatMap { ["--add-dir",$0] }
            if !model.isEmpty { args += ["--model", model] }
            if !session.isEmpty { args += ["--resume", session] }
        case "cursor":
            args = ["--print", "--output-format", "stream-json"]
            if permission != "agent" { args += ["--mode", permission == "read" ? "ask" : "plan"] }
            if !model.isEmpty { args += ["--model", model] }
            if !session.isEmpty { args += ["--resume", session] }
        default:
            args = strings(profile.string("arguments"))
        }
        arguments = args
    }
}

// One accumulator per turn. Complete assistant messages replace their own streaming preview.
struct RunTranscript {
    let adapter: String
    init(adapter: String) { self.adapter = adapter }
    private var committed = ""
    private var partial = ""
    private var openCodePart = ""
    var text: String {
        if partial.isEmpty { return committed }
        return committed.isEmpty ? partial : committed + "\n\n" + partial
    }
    var meter = RunMeter()
    var activity: [String] = []
    var session = ""
    var failure = ""
    var diagnostic = ""

    private mutating func commit(_ value: String) {
        if !value.isEmpty { committed += (committed.isEmpty ? "" : "\n\n") + value }
        partial = ""
    }

    private mutating func trace(_ value: String) {
        let entry = String(value.prefix(500))
        guard !entry.isEmpty, activity.last != entry else { return }
        activity.append(entry)
        if activity.count > 120 { activity.removeFirst() }
    }

    mutating func receive(_ line: String) {
        if adapter == "stdio" { committed += line; return }
        guard let event = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? Record else {
            if !line.isEmpty { diagnostic = String(line.suffix(1500)) }
            return
        }
        meter.consume(adapter:adapter,event:event)
        switch adapter {
        case "codex": codex(event)
        case "claude": claude(event)
        case "gemini": gemini(event)
        case "opencode": openCode(event)
        case "copilot": copilot(event)
        case "cursor":
            if event.string("type") == "tool_call", let call = event["tool_call"] as? Record,
               let name = call.keys.sorted().first, let tool = call[name] as? Record {
                let path = (tool["args"] as? Record)?.string("path").nonempty
                trace([name, path].compactMap { $0 }.joined(separator: " · "))
            } else { claude(event) } // Cursor shares the system, assistant and result envelopes.
        default: break
        }
    }

    private mutating func copilot(_ event: Record) {
        guard event.string("agentId").isEmpty else { return }
        let data = event["data"] as? Record ?? [:]
        if let id = data.string("sessionId").nonempty ?? event.string("sessionId").nonempty { session = id }
        switch event.string("type") {
        case "assistant.message_delta": partial += data.string("deltaContent")
        case "assistant.message":
            if let full = data.string("content").nonempty { commit(full) }
        case "tool.execution_start": trace(data.string("toolName"))
        case "session.error": failure = data.string("message").nonempty ?? "GitHub Copilot CLI 执行失败。"
        case "result" where event.string("resultType") == "error":
            failure = event.string("message").nonempty ?? data.string("message").nonempty ?? "GitHub Copilot CLI 执行失败。"
        default: break
        }
    }

    private mutating func openCode(_ event: Record) {
        if !event.string("sessionID").isEmpty { session = event.string("sessionID") }
        let part = event["part"] as? Record ?? [:]
        switch event.string("type") {
        case "text":
            let id = part.string("id")
            if !id.isEmpty && openCodePart == id { committed += part.string("text") }
            else { commit(part.string("text")) }
            openCodePart = id
        case "tool_use": trace((part["state"] as? Record)?.string("title").nonempty ?? part.string("tool"))
        case "error":
            let error = event["error"] as? Record ?? [:]
            failure = (error["data"] as? Record)?.string("message").nonempty ?? error.string("message").nonempty ??
                error.string("name").nonempty ?? "OpenCode 执行失败。"
        default: break
        }
    }

    private mutating func gemini(_ event: Record) {
        switch event.string("type") {
        case "init": session = event.string("session_id")
        case "message" where event.string("role") == "assistant":
            if event.flag("delta") { partial += event.string("content") }
            else { commit(event.string("content")) }
        case "tool_use": trace(event.string("tool_name"))
        case "error": diagnostic = event.string("message")
        case "result" where event.string("status") == "error":
            failure = (event["error"] as? Record)?.string("message").nonempty ?? diagnostic.nonempty ?? "Gemini CLI 执行失败。"
        default: break
        }
    }

    private mutating func codex(_ event: Record) {
        let type = event.string("type")
        switch type {
        case "thread.started": session = event.string("thread_id")
        case "error": diagnostic = event.string("message")
        case "turn.failed": failure = (event["error"] as? Record)?.string("message").nonempty ?? diagnostic.nonempty ?? "Codex 执行失败。"
        case "item.started", "item.updated", "item.completed":
            guard let item = event["item"] as? Record else { return }
            switch item.string("type") {
            case "agent_message":
                if type == "item.completed" { commit(item.string("text")) }
                else { partial = item.string("text") }
            case "command_execution": trace(item.string("command"))
            case "file_change":
                for file in item["changes"] as? [Record] ?? [] { trace("文件 · " + file.string("path")) }
            case "mcp_tool_call": trace(item.string("server") + " · " + item.string("tool"))
            case "web_search": trace("搜索 · " + item.string("query"))
            default: break
            }
        default: break
        }
    }

    private mutating func claude(_ event: Record) {
        if !event.string("session_id").isEmpty { session = event.string("session_id") }
        switch event.string("type") {
        case "stream_event":
            guard let update = event["event"] as? Record else { return }
            if update.string("type") == "content_block_delta", let delta = update["delta"] as? Record,
               delta.string("type") == "text_delta" { partial += delta.string("text") }
        case "assistant":
            guard let message = event["message"] as? Record, let blocks = message["content"] as? [Record] else { return }
            let body = blocks.filter { $0.string("type") == "text" }.map { $0.string("text") }.joined(separator: "\n")
            if !body.isEmpty { commit(body) }
            for block in blocks where block.string("type") == "tool_use" {
                let input = block["input"] as? Record ?? [:]
                let detail = ["file_path", "pattern", "command"].map { input.string($0) }.first { !$0.isEmpty }
                trace([block.string("name"), detail].compactMap { $0 }.joined(separator: " · "))
            }
        case "result":
            let result = event.string("result")
            if event.flag("is_error") || event.string("subtype").hasPrefix("error") {
                let errors = (event["errors"] as? [String] ?? []).joined(separator: "\n")
                failure = !result.isEmpty ? result : (errors.isEmpty ? "Claude Code 执行失败。" : errors)
            } else if committed.isEmpty && !result.isEmpty { commit(result) }
        default: break
        }
    }
}

// Pipes are drained independently so a verbose CLI cannot block on stderr while writing stdout.
final class AgentRun {
    let process = Process()
    private(set) var transcript: RunTranscript
    private(set) var cancelled = false
    private(set) var stderr = ""
    private var groupID: pid_t?
    var changed: (() -> Void)?
    var finished: ((Int32) -> Void)?

    init(adapter: String) { transcript = RunTranscript(adapter: adapter) }

    func start(_ plan: LaunchPlan, directory: URL, prompt: String) throws {
        transcript.session = plan.priorSession
        let input = Pipe(), output = Pipe(), errors = Pipe()
        process.executableURL = plan.executable
        process.arguments = plan.arguments
        process.currentDirectoryURL = directory
        var env = LaunchPlan.environment
        // The selected Claude tools are known up front. Do not advertise deferred tools.
        if plan.adapter == "claude" { env["ENABLE_TOOL_SEARCH"] = "false" }
        env["PATH", default: ""] += ":" + plan.executable.deletingLastPathComponent().path
        process.environment = env
        process.standardInput = input
        process.standardOutput = output
        process.standardError = errors
        try process.run()
        let pid = process.processIdentifier
        if getpgid(pid) == pid { groupID = pid }
        let workers = DispatchGroup()
        let queue = DispatchQueue.global(qos: .userInitiated)
        let plain = plan.adapter == "stdio"
        queue.async(group: workers) {
            var pending = Data()
            let reader = output.fileHandleForReading
            while true {
                let chunk = reader.availableData
                pending.append(chunk)
                if plain {
                    // A pipe read may end inside a UTF-8 character.
                    var take = pending.count
                    if !chunk.isEmpty, let last = pending.last, last >= 0x80 {
                        let tail = pending.suffix(4)
                        if let lead = tail.lastIndex(where: { $0 >= 0xC0 }) {
                            let byte = tail[lead]
                            let need = byte < 0xE0 ? 2 : (byte < 0xF0 ? 3 : 4)
                            if pending.endIndex - lead < need { take = lead - pending.startIndex }
                        }
                    }
                    if take > 0 {
                        let text = String(decoding: pending.prefix(take), as: UTF8.self)
                        self.deliver(text)
                        pending.removeFirst(take)
                    }
                } else {
                    while let newline = pending.firstIndex(of: 10) {
                        self.deliver(String(decoding: pending[..<newline], as: UTF8.self))
                        pending.removeSubrange(...newline)
                    }
                }
                if chunk.isEmpty { break }
            }
            if !pending.isEmpty { self.deliver(String(decoding: pending, as: UTF8.self)) }
        }
        queue.async(group: workers) {
            let reader = errors.fileHandleForReading
            var tail = Data()
            while true {
                let chunk = reader.availableData
                if chunk.isEmpty { break }
                tail.append(chunk)
                if tail.count > 6144 { tail.removeFirst(tail.count - 6144) }
            }
            let value = String(decoding: tail, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            DispatchQueue.main.async { self.stderr = value }
        }
        queue.async {
            let writer = input.fileHandleForWriting
            defer { try? writer.close() }
            try? writer.write(contentsOf: Data(prompt.utf8))
        }
        queue.async(group: workers) { self.process.waitUntilExit() }
        workers.notify(queue: .main) { self.finished?(self.process.terminationStatus) }
    }

    private func deliver(_ value: String) {
        DispatchQueue.main.async {
            self.transcript.receive(value)
            self.changed?()
        }
    }

    func stop(immediately: Bool = false) {
        cancelled = true
        let signal = immediately ? SIGKILL : SIGTERM
        if let groupID { kill(-groupID, signal) }
        else if process.isRunning { kill(process.processIdentifier, signal) }
        if !immediately {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                guard let self, self.finished != nil else { return }
                self.stop(immediately: true)
            }
        }
    }
}
