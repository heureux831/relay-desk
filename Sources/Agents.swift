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
        let adapter = Adapter(rawValue: harness.string("adapter"))!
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
        let adapter = Adapter(rawValue: harness.string("adapter"))!
        let mode = input.string("permission"), approval = input.string("approval")
        guard ["confirm","direct"].contains(approval) else { throw DeskError("请选择本轮审批策略。") }
        if let raw = input["tools"], !(raw is NSNull), !(raw is [String]) { throw DeskError("工具清单无效。") }
        let tools = try adapter.validatedTools(input["tools"] as? [String], mode: mode)
        let persisted: Any = try tools.map { try encoded($0) } as Any? ?? NSNull()
        let id = input.string("id").nonempty ?? identifier()
        if !input.string("id").isEmpty {
            guard try !db.first("SELECT builtin FROM agents WHERE id=?", [id]).flag("builtin") else {
                throw DeskError("基础 Agent 随 Harness 配置更新。")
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
