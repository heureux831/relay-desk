import Foundation

extension Workspace {
    func syncBaseAgents() throws {
        try db.execute("""
            INSERT INTO agents(id,harnessId,name,builtin)
            SELECT 'base:' || id,id,name,1 FROM harnesses WHERE true
            ON CONFLICT(id) DO UPDATE SET name=excluded.name WHERE agents.builtin=1
            """)
        try db.execute("UPDATE threads SET defaultAgentId='base:' || harnessId WHERE defaultAgentId IS NULL")
    }

    func agents() throws -> [Record] {
        try db.rows("SELECT * FROM agents ORDER BY builtin DESC, rowid").map { row in
            var item = row
            if let raw = row["tools"] as? String { item["tools"] = strings(raw) }
            return item
        }
    }

    func agentDraft(_ input: Record) throws -> Record {
        let description = try input.required("description","请描述这个岗位负责什么。")
        let harness = try db.first("SELECT * FROM harnesses WHERE id=?", [input.string("harnessId")])
        let adapter = try Adapter(profile:harness)
        let mode = adapter.modes[0]["id"]!
        let text = description.trimmingCharacters(in: CharacterSet(charactersIn: "。.!！ \n"))
        let tail = text.components(separatedBy: "的").last ?? text
        let name = tail.count <= 16 && !tail.isEmpty ? tail : String(text.prefix(16))
        var result: Record = ["name": name, "remit": description, "boundary": "仅处理上述职责范围内的工作。超出范围时先说明需要的授权。",
                              "harnessId": harness.string("id"), "permission": mode, "approval": "confirm"]
        if let tools = adapter.toolNames(mode) { result["tools"] = tools }
        return result
    }

    @discardableResult
    func saveAgent(_ input: Record) throws -> String {
        let name = try input.required("name","请填写 Agent 名称。")
        let remit = try input.required("remit","请填写岗位职责。")
        let harness = try db.first("SELECT * FROM harnesses WHERE id=?", [input.string("harnessId")])
        let adapter = try Adapter(profile:harness)
        let mode = input.string("permission"), approval = input.string("approval")
        guard ["confirm","direct"].contains(approval) else { throw DeskError("请选择本轮审批策略。") }
        if let raw = input["tools"], !(raw is NSNull), !(raw is [String]) { throw DeskError("工具清单无效。") }
        let tools = try adapter.validatedTools(input["tools"] as? [String], mode: mode)
        let persisted: Any = try tools.map { try encoded($0) } as Any? ?? NSNull()
        let id = input.string("id").nonempty ?? identifier()
        if !input.string("id").isEmpty {
            guard try !db.first("SELECT builtin FROM agents WHERE id=?", [id]).flag("builtin") else {
                throw DeskError("基础 Agent 随编程工具配置更新。")
            }
        }
        try db.execute("""
            INSERT INTO agents(id,harnessId,name,remit,boundary,permission,tools,approval) VALUES(?,?,?,?,?,?,?,?)
            ON CONFLICT(id) DO UPDATE SET harnessId=excluded.harnessId,name=excluded.name,remit=excluded.remit,
              boundary=excluded.boundary,permission=excluded.permission,tools=excluded.tools,approval=excluded.approval
            """, [id,harness.string("id"),name,remit,input.string("boundary"),mode,persisted,approval])
        return id
    }

    func toggleAgent(_ input: Record) throws {
        let id = input.string("id")
        guard try !db.first("SELECT builtin FROM agents WHERE id=?", [id]).flag("builtin") else {
            throw DeskError("基础 Agent 始终可选。")
        }
        try db.execute("UPDATE agents SET enabled=? WHERE id=?", [input.flag("enabled"),id])
    }
}

struct TurnRoute {
    let agent: Record
    let profile: Record
    let adapter: Adapter
    let defaultAgent: Record
    let defaultMode: String
    let mode: String
    let tools: [String]?
    let modelOverrides: [String: String]
    let snapshot: String

    var role: String {
        guard !agent.flag("builtin") else { return "" }
        return "Assigned role: \(agent.string("name"))\nResponsibilities: \(agent.string("remit"))\nBoundaries: \(agent.string("boundary"))"
    }
}
struct PendingConsent {
    let input: Record
    let scope: String
    let expiry: Double
}

extension Workspace {
    func route(_ input: Record, previous: Record) throws -> TurnRoute {
        let legacyBase = input.string("harnessId").nonempty.map { "base:" + $0 }
        let defaultID = input.string("defaultAgentId").nonempty ?? legacyBase ?? previous.string("defaultAgentId")
        let home = try db.first("SELECT * FROM agents WHERE id=?", [defaultID])
        let explicitRecipient = input.string("recipientId").nonempty
        let recipient = explicitRecipient ?? defaultID
        let agent = recipient == defaultID ? home : try db.first("SELECT * FROM agents WHERE id=?", [recipient])
        guard agent.flag("enabled") else { throw DeskError("接收者已停用。请选择其他 Agent，或在 Agent 页面重新启用。") }
        let profileID = agent.string("harnessId")
        var profile = try db.first("SELECT * FROM harnesses WHERE id=?", [profileID])
        let kind = try Adapter(profile:profile)
        var models = try previous.threadModels()
        if let requested = input["model"] {
            guard input["modelProfileId"] == nil || input.string("modelProfileId") == profileID else {
                throw DeskError("接收者的编程工具已更改，请重新选择模型。")
            }
            let id = try modelID(requested)
            guard kind != .stdio || id.isEmpty else { throw DeskError("此命令自行管理模型。") }
            models[profileID] = id.nonempty
        }
        profile["model"] = kind == .stdio ? "" : models[profileID] ?? profile.string("model")
        let homeProfile = home.string("harnessId") == profile.string("id") ? profile :
            try db.first("SELECT * FROM harnesses WHERE id=?", [home.string("harnessId")])
        let homeKind = try Adapter(profile:homeProfile)
        let baseMode = input.string("permission").nonempty ?? previous.string("permission").nonempty ?? homeKind.modes[0]["id"]!
        let homeMode = home.flag("builtin") ? baseMode : home.string("permission")
        try LaunchPlan.validate(adapter: homeKind.rawValue, permission: homeMode)
        let mode = explicitRecipient == nil ? homeMode :
            (agent.flag("builtin") ? kind.modes[0]["id"]! : agent.string("permission"))
        let tools = try kind.validatedTools((agent["tools"] as? String).map(strings), mode: mode)
        let snapshot = try encoded(["agentId": recipient, "name":agent.string("name"), "builtin":agent.flag("builtin"),
            "remit":agent.string("remit"), "boundary":agent.string("boundary"), "harnessId":profile.string("id"),
            "harness":profile.string("name"), "adapter":kind.rawValue, "model":profile.string("model"),
            "executable":profile.string("executable"), "arguments":strings(profile.string("arguments")),
            "permission":mode, "approval":agent.string("approval"), "tools":tools as Any? ?? NSNull()] as Record)
        return TurnRoute(agent:agent,profile:profile,adapter:kind,defaultAgent:home,defaultMode:homeMode,mode:mode,tools:tools,modelOverrides:models,snapshot:snapshot)
    }

    func submitTurn(_ input: Record) throws -> Any {
        _ = try input.required("text","消息不能为空。")
        let tid = input.string("threadId")
        let previous: Record = tid.isEmpty ? [:] : try db.first("SELECT * FROM threads WHERE id=?", [tid])
        let route = try route(input,previous:previous)
        guard route.agent.string("approval") == "confirm" else { return try send(input) }
        let project = tid.isEmpty ? input.string("projectId") : previous.string("projectId")
        let folders = try turnFolders(project,route:route)
        let memories = try turnMemories(input,project:project,thread:tid)
        let selected = try attachedSkills(input,project:project)
        _ = try LaunchPlan(profile:route.profile,permission:route.mode,session:"",tools:route.tools,additionalFolders:Array(folders.dropFirst()))
        let key = identifier()
        consents = consents.filter { $0.value.expiry > timestamp() }
        consents[key] = PendingConsent(input:input,scope:try consentScope(route,previous:previous,folders:folders,memoryKey:memories.fingerprint(),skillKeys:selected.map(\.digest)),expiry:timestamp()+600)
        return ["approvalId":key,"agent":route.agent.string("name"),"harness":route.profile.string("name"),"folder":folders.first ?? "独立对话工作目录","folders":folders,"memories":memories.entries,"skills":selected.map(\.name),
                "mode":route.mode,"adapter":route.adapter.rawValue,"model":route.profile.string("model"),"tools":route.tools as Any? ?? NSNull(),"text":input.string("text")] as Record
    }

    func consentScope(_ route: TurnRoute, previous: Record, folders: [String], memoryKey: String, skillKeys: [String]) throws -> String {
        try encoded([try encoded(skillKeys),memoryKey,try encoded(folders),route.snapshot,route.defaultAgent.string("id"),route.defaultMode,previous.string("id"),
                     previous.string("projectId"),String((previous["updated"] as? NSNumber)?.doubleValue ?? 0)])
    }

    func resolveConsent(_ input: Record) throws -> Any {
        guard let pending = consents.removeValue(forKey: input.string("id")), pending.expiry > timestamp() else {
            throw DeskError("本次确认已失效，请重新发送。")
        }
        guard input.flag("allow") else { return false }
        return try send(pending.input,consent:pending.scope)
    }
}
