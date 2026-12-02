import Foundation

// WKWebView represents JSON numbers as doubles. Preserve existing numeric IDs when they are exact.
func webRowID(_ row: Record, key: String) -> Record {
    let safe: Int64 = 9_007_199_254_740_991
    guard let id = row[key] as? Int64, id < -safe || id > safe else { return row }
    var result = row
    result[key] = String(id)
    return result
}

private func webRowIDs(_ reply: Record, list: String, key: String) -> Record {
    guard let rows = reply[list] as? [Record] else { return reply }
    var result = reply
    result[list] = rows.map { webRowID($0,key:key) }
    return result
}

extension Workspace {
    func perform(_ action: String, input: Record) throws -> Any {
        switch action {
        case "state": return try state()
        case "preference.set": try setPreference(input)
        case "project.primary": try changeProjectFolder(input,makePrimary:true)
        case "project.detach": try changeProjectFolder(input,makePrimary:false)
        case "thread": return try webRowIDs(thread(input.string("id")),list:"messages",key:"id")
        case "thread.rename": try renameThread(input)
        case "thread.pin": try pinThread(input)
        case "usage": return try webRowIDs(usage(input),list:"runs",key:"messageId")
        case "usage.run": return try webRowID(runDetail(input),key:"messageId")
        case "memory.list": return try memories()
        case "memory.preview": return try previewMemories(input)
        case "memory.save": return try saveMemory(input)
        case "memory.toggle": try db.execute("UPDATE memories SET enabled=? WHERE id=?",[input.flag("enabled"),input.string("id")])
        case "memory.delete": try db.execute("DELETE FROM memories WHERE id=?",[input.string("id")])
        case "search": return try search(input.string("query"))
        case "skills": return try skills(project: input.string("projectId")).map(\.record)
        case "models": return try modelOptions(input.string("harnessId"))
        case "send": return try submitTurn(input)
        case "approval.resolve": return try resolveConsent(input)
        case "stop": stop(input.string("id"))
        case "agent.draft": return try agentDraft(input)
        case "agent.save": return try saveAgent(input)
        case "agent.toggle": try toggleAgent(input)
        case "harness.save": try saveHarness(input)
        case "plugin.toggle": try togglePlugin(input.string("id"), enabled: input.flag("enabled"))
        case "plugin.skills":
            let plugin = try db.first("SELECT * FROM plugins WHERE id=?", [input.string("id")])
            return catalog.pluginSkills(at: URL(fileURLWithPath: plugin.string("path")), name: plugin.string("name")).map(\.record)
        case "task.save": try saveTask(input)
        case "task.toggle": try toggleTask(input)
        case "task.run": return try runTask(input.string("id"))
        case "task.delete": try db.execute("DELETE FROM tasks WHERE id=?", [input.string("id")])
        default: throw DeskError("未知操作。")
        }
        return true
    }
}
