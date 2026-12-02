import Darwin
import Foundation

private final class ActiveTurn {
    let run: AgentRun
    let started = ProcessInfo.processInfo.systemUptime
    let messageId: Int64
    let sessionKey: String
    var update: DispatchWorkItem?
    var lastCheckpoint: Double = 0

    init(run: AgentRun, messageId: Int64, sessionKey: String) {
        self.run = run
        self.messageId = messageId
        self.sessionKey = sessionKey
    }
}

// The native bridge, timer and runner callbacks enter on the main queue.
final class Workspace {
    let root: URL
    let db: Database
    let catalog: SkillCatalog
    var consents: [String: PendingConsent] = [:]
    private let lock: FileHandle
    private var turns: [String: ActiveTurn] = [:]
    var notify: ((String, Record) -> Void)?

    init(root: URL, resources: URL, home: URL = FileManager.default.homeDirectoryForCurrentUser) throws {
        self.root = root
        catalog = SkillCatalog(home: home)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let fd = open(root.appendingPathComponent("workspace.lock").path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw DeskError("无法打开数据目录。") }
        let lockFile = FileHandle(fileDescriptor:fd,closeOnDealloc:true)
        guard flock(lockFile.fileDescriptor, LOCK_EX | LOCK_NB) == 0 else {
            throw DeskError("另一个 Relay Desk 窗口正在使用此数据目录。")
        }
        lock = lockFile
        db = try Database(at: root.appendingPathComponent("workspace.sqlite3"))
        let kit = resources.appendingPathComponent("developer-kit").path
        try db.transaction {
            for adapter in Adapter.allCases where adapter != .stdio {
                try db.execute("INSERT OR IGNORE INTO harnesses VALUES(?,?,?,?,?,?)",
                               [adapter.rawValue, adapter.name, adapter.rawValue, adapter.executable, "", "[]"])
            }
            try syncBaseAgents()
            try db.execute("""
                INSERT INTO plugins(id,name,detail,path,enabled) VALUES('developer-kit','开发工作流','梳理项目、审阅改动和规划实现步骤。',?,1)
                ON CONFLICT(id) DO UPDATE SET path=excluded.path
                """, [kit])
            try db.execute("""
                UPDATE messages SET status='stopped', error='应用已退出，本次运行中断。' WHERE status='running'
                """)
        }
    }

    func state() throws -> Record {
        let profiles = try db.rows("SELECT * FROM harnesses ORDER BY rowid").map { row -> Record in
            var result = row
            let supported = Adapter(rawValue:row.string("adapter")) != nil
            result["supported"] = supported
            result["available"] = supported && LaunchPlan.locate(row.string("executable")) != nil
            result["arguments"] = strings(row.string("arguments"))
            return result
        }
        let plugins = try db.rows("SELECT * FROM plugins ORDER BY rowid").map { row -> Record in
            var result = row
            result["count"] = catalog.pluginSkills(at: URL(fileURLWithPath: row.string("path")), name: row.string("name")).count
            return result
        }
        return [
            "preferences": try preferences(),
            "projects": try projectsWithFolders(),
            "threads": try db.rows("SELECT id,projectId,title,harnessId,permission,defaultAgentId,updated,pinned FROM threads ORDER BY updated DESC, rowid DESC"),
            "tasks": try db.rows("SELECT * FROM tasks ORDER BY rowid DESC"),
            "agents": try agents(), "harnesses": profiles, "adapters": Adapter.allCases.map(\.record), "plugins": plugins, "running": Array(turns.keys)
        ]
    }

    func thread(_ id: String) throws -> Record {
        var record = try db.first("SELECT id,projectId,title,harnessId,permission,defaultAgentId,pinned,modelOverrides FROM threads WHERE id=?", [id])
        record["modelOverrides"] = try record.threadModels()
        record["messages"] = try db.rows("SELECT * FROM messages WHERE threadId=? ORDER BY id", [id]).map { row -> Record in
            var item = row
            item["skills"] = strings(row.string("skills"))
            item["activity"] = strings(row.string("activity"))
            if let active = turns[id], (row["id"] as? Int64) == active.messageId {
                item["body"] = active.run.transcript.text
                item["activity"] = active.run.transcript.activity
            }
            return item
        }
        return record
    }

    func search(_ query: String) throws -> [Record] {
        try db.rows("""
            SELECT t.id,t.title,p.name AS projectName,t.updated,
              (SELECT substr(m.body, max(1,instr(lower(m.body),lower(?))-22),115) FROM messages m
               WHERE m.threadId=t.id AND instr(lower(m.body),lower(?))>0 ORDER BY m.id DESC LIMIT 1) AS snippet
            FROM threads t LEFT JOIN projects p ON p.id=t.projectId
            WHERE instr(lower(t.title),lower(?))>0 OR EXISTS
              (SELECT 1 FROM messages m WHERE m.threadId=t.id AND instr(lower(m.body),lower(?))>0)
            ORDER BY t.updated DESC LIMIT 80
            """, [query, query, query, query])
    }

    func renameThread(_ input: Record) throws {
        let title = try input.required("title","请填写对话名称。")
        guard title.count <= 120 && !title.contains(where:\.isNewline) else {
            throw DeskError("对话名称限一行，最多 120 个字符。")
        }
        let id = try db.first("SELECT id FROM threads WHERE id=?",[input.string("id")]).string("id")
        try db.execute("UPDATE threads SET title=? WHERE id=?",[title,id])
    }

    func pinThread(_ input: Record) throws {
        guard let pinned = input["pinned"] as? Bool else { throw DeskError("请选择置顶状态。") }
        let id = try db.first("SELECT id FROM threads WHERE id=?",[input.string("id")]).string("id")
        try db.execute("UPDATE threads SET pinned=? WHERE id=?",[pinned,id])
    }

    func importPlugin(_ folder: URL) throws {
        let url = folder.standardizedFileURL.resolvingSymlinksInPath()
        let (name, detail) = try catalog.pluginInfo(at: url)
        try db.execute("""
            INSERT INTO plugins(id,name,detail,path,enabled) VALUES(?,?,?,?,1)
            ON CONFLICT(path) DO UPDATE SET enabled=1,name=excluded.name,detail=excluded.detail
            """, [identifier(), name, detail, url.path])
    }

    func skills(project: String) throws -> [Skill] {
        catalog.discover(project: try projectFolder(project), plugins: try db.rows("SELECT * FROM plugins ORDER BY rowid"))
    }

    func attachedSkills(_ input: Record, project: String) throws -> [AttachedSkill] {
        guard let raw = input["skills"] else { return [] }
        guard let ids = raw as? [String] else { throw DeskError("选中的技能列表无效。") }
        guard !ids.isEmpty else { return [] }
        let available = try skills(project:project)
        return try ids.map { id in
            guard let skill = available.first(where: { $0.url.path == id }) else {
                throw DeskError("选中的 Skill 已移动或停用，请重新选择。")
            }
            return try AttachedSkill(skill)
        }
    }

    func saveHarness(_ input: Record) throws {
        let name = try input.required("name", "请填写编程工具名称。")
        let command = try input.required("executable", "请填写可执行命令。")
        let adapter = input.string("adapter")
        guard Adapter(rawValue: adapter) != nil else { throw DeskError("未知的适配协议。") }
        let id = input.string("id").isEmpty ? identifier() : input.string("id")
        if let old = try db.rows("SELECT adapter FROM harnesses WHERE id=?", [id]).first,
           old.string("adapter") != adapter { throw DeskError("已有编程工具的协议不可更改，请新增配置。") }
        let args = adapter == "stdio" ? (input["arguments"] as? [String] ?? []) : []
        let model = adapter == "stdio" ? "" : try modelID(input["model"] ?? "")
        try db.transaction {
            try db.execute("""
            INSERT INTO harnesses VALUES(?,?,?,?,?,?) ON CONFLICT(id) DO UPDATE SET
              name=excluded.name, executable=excluded.executable, model=excluded.model, arguments=excluded.arguments
            """, [id, name, adapter, command, model, try encoded(args)])
            try syncBaseAgents()
        }
    }

    private func replay(threadId: String) throws -> String {
        let history = try db.rows("""
            SELECT role,body FROM messages WHERE threadId=? AND status='done' AND body!='' ORDER BY id DESC LIMIT 60
            """, [threadId])
        var remaining = 60_000
        var messages: [Record] = []
        for row in history {
            let body = String(row.string("body").suffix(remaining))
            messages.append(["role": row.string("role"), "content": body])
            remaining -= body.count
            if remaining <= 0 { break }
        }
        guard !messages.isEmpty else { return "" }
        return "Recent conversation history (oldest first):\n\(try encoded(Array(messages.reversed())))\n\n"
    }

    @discardableResult
    func send(_ input: Record, task: Record? = nil, nextAt: Double? = nil, consent: String? = nil) throws -> String {
        let text = try input.required("text", "消息不能为空。")
        let fresh = input.string("threadId").isEmpty
        let id = fresh ? identifier() : input.string("threadId")
        guard turns[id] == nil else { throw DeskError("上一轮仍在运行。") }
        let old: Record = fresh ? [:] : try db.first("SELECT * FROM threads WHERE id=?", [id])
        let route = try route(input,previous:old)
        let project = fresh ? input.string("projectId") : old.string("projectId")
        let paths = try turnFolders(project, route:route)
        let memories = try turnMemories(input,project:project,thread:old.string("id"))
        let memoryKey = try memories.fingerprint()
        let selected = try attachedSkills(input,project:project)
        let skillKeys = selected.map(\.digest)
        if consent != nil || route.agent.string("approval") == "confirm" {
            guard consent == (try consentScope(route,previous:old,folders:paths,memoryKey:memoryKey,skillKeys:skillKeys)) else {
                throw DeskError("需要重新确认本轮配置，CLI 尚未启动。")
            }
        }
        let folder = paths.first.map { URL(fileURLWithPath:$0,isDirectory:true) } ?? root.appendingPathComponent("workspaces/\(id)", isDirectory: true)
        if project.isEmpty { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
        let profile = route.profile, permission = route.mode
        let key = try encoded([route.snapshot, try encoded(paths), memoryKey] + skillKeys)
        let session = old.string("sessionKey") == key ? old.string("sessionId") : ""
        let plan = try LaunchPlan(profile: profile, permission: permission, session: session, tools:route.tools, role:route.role, additionalFolders:Array(paths.dropFirst()))
        var prompt = !fresh && session.isEmpty ? try replay(threadId: id) : ""
        if !route.role.isEmpty && plan.adapter != "claude" { prompt = route.role + "\n\n" + prompt }
        if paths.count > 1 {
            prompt += "Project folders (primary first), within the current tool permissions:\n" + (try encoded(paths)) + "\n\n"
        }
        prompt += try memories.prompt()
        for skill in selected { prompt += skill.instructions + "\n\n" }
        prompt += prompt.isEmpty ? text : "Current user request:\n" + text
        let now = timestamp()
        let names = try encoded(selected.map(\.name))
        let models = try encoded(route.modelOverrides)
        let messageID: Int64 = try db.transaction {
            if fresh {
                let title = task?.string("name") ?? String(text.split(whereSeparator: \.isNewline).joined(separator: " ").prefix(44))
                try db.execute("INSERT INTO threads(id,projectId,title,harnessId,permission,updated,defaultAgentId,modelOverrides) VALUES(?,?,?,?,?,?,?,?)",
                               [id, nullable(project), title, route.defaultAgent.string("harnessId"), route.defaultMode, now, route.defaultAgent.string("id"), models])
            } else {
                try db.execute("UPDATE threads SET defaultAgentId=?,harnessId=?,permission=?,updated=?,modelOverrides=?,sessionId='',sessionKey='' WHERE id=?",
                               [route.defaultAgent.string("id"),route.defaultAgent.string("harnessId"), route.defaultMode, now, models, id])
            }
            for (role, body, status) in [("user", text, "done"), ("assistant", "", "running")] {
                try db.execute("""
                    INSERT INTO messages(threadId,role,body,status,harness,permission,skills,created,agentId,agentName,agentSnapshot,harnessId) VALUES(?,?,?,?,?,?,?,?,?,?,?,?)
                    """, [id, role, body, status, profile.string("name"), permission, names, now,
                          route.agent.string("id"),route.agent.string("name"),route.snapshot,profile.string("id")])
            }
            let message = try db.first("SELECT last_insert_rowid() AS id")["id"] as! Int64
            try db.execute("INSERT INTO runs(messageId,started) VALUES(?,?)",[message,now])
            if let task {
                try db.execute("UPDATE tasks SET lastThreadId=?,lastError='' WHERE id=?", [id, task.string("id")])
                if let nextAt { try db.execute("UPDATE tasks SET nextAt=? WHERE id=?", [nextAt, task.string("id")]) }
            }
            return message
        }
        let run = AgentRun(adapter: plan.adapter)
        let turn = ActiveTurn(run: run, messageId: messageID, sessionKey: key)
        turns[id] = turn
        run.changed = { [weak self] in self?.queueProgress(id) }
        run.finished = { [weak self] code in self?.finish(id, code: code) }
        do { try run.start(plan, directory: folder, prompt: prompt) }
        catch { finish(id, code: -1, launchError: error.localizedDescription) }
        notify?("state", [:])
        return id
    }

    private func queueProgress(_ id: String) {
        guard let turn = turns[id], turn.update == nil else { return }
        let work = DispatchWorkItem { [weak self, weak turn] in
            guard let self, let turn else { return }
            turn.update = nil
            let output = turn.run.transcript
            if timestamp() - turn.lastCheckpoint >= 1 {
                do {
                    try self.db.execute("UPDATE messages SET body=?,activity=? WHERE id=?",
                                        [output.text, try encoded(output.activity), turn.messageId])
                    try self.saveMetrics(output.meter.values,id:turn.messageId)
                    turn.lastCheckpoint = timestamp()
                } catch { self.notify?("notice", ["message": error.localizedDescription]) }
            }
            self.notify?("progress", ["threadId": id, "id": turn.messageId, "body": output.text, "activity": output.activity])
        }
        turn.update = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.075, execute: work)
    }

    private func finish(_ id: String, code: Int32, launchError: String = "") {
        guard let turn = turns.removeValue(forKey: id) else { return }
        turn.update?.cancel()
        let run = turn.run
        run.changed = nil
        run.finished = nil
        let out = run.transcript
        var status = "done"
        var message = launchError.isEmpty ? out.failure : launchError
        if run.cancelled { status = "stopped"; message = "运行已停止。" }
        else if code != 0 || !message.isEmpty || (out.text.isEmpty && out.activity.isEmpty) {
            status = "failed"
            if message.isEmpty {
                message = [out.diagnostic, run.stderr].first(where: { !$0.isEmpty }) ??
                    (code == 0 ? "编程工具未返回内容，请检查协议和模型配置。" : "编程工具退出，状态码 \(code)。")
            }
            if out.adapter == "gemini", code == 55, run.stderr.localizedCaseInsensitiveContains("trust") {
                message = "Gemini CLI 尚未信任这个工作目录。确认目录内容后，可在输入框的权限菜单选择「信任目录 · 计划」或「信任目录 · 编辑」，再发送消息。"
            }
        }
        do {
            try db.transaction {
                try db.execute("UPDATE messages SET body=?,activity=?,status=?,error=? WHERE id=?",
                               [out.text, try encoded(out.activity), status, message, turn.messageId])
                try db.execute("UPDATE threads SET updated=?,sessionId=?,sessionKey=? WHERE id=?",
                               [timestamp(), status == "done" ? out.session : "", status == "done" ? turn.sessionKey : "", id])
                try saveMetrics(out.meter.values,id:turn.messageId)
                try db.execute("UPDATE runs SET elapsed=? WHERE messageId=?",[max(0,ProcessInfo.processInfo.systemUptime-turn.started),turn.messageId])
                try db.execute("UPDATE tasks SET lastError=? WHERE lastThreadId=?", [message, id])
            }
        } catch { notify?("notice", ["message": error.localizedDescription]) }
        notify?("finished", ["threadId": id])
    }

    func stop(_ id: String) { turns[id]?.run.stop() }

    func shutdown() {
        for id in Array(turns.keys) {
            turns[id]?.run.stop(immediately: true)
            finish(id, code: -1)
        }
    }

    func togglePlugin(_ id: String, enabled: Bool) throws {
        try db.execute("UPDATE plugins SET enabled=? WHERE id=?", [enabled, id])
    }
}
