import CryptoKit
import Foundation

struct TurnMemories {
    let entries: [Record]
    let skipped: Int

    init(_ candidates: [Record], limit: Int = 6000) {
        var remaining = limit, selected: [Record] = []
        for row in candidates {
            let length = row.string("body").count
            if length <= remaining {
                selected.append(row)
                remaining -= length
            }
        }
        entries = selected
        skipped = candidates.count - selected.count
    }

    func fingerprint() throws -> String {
        let material = try encoded(entries.map { [$0.string("id"),$0.string("scope"),$0.string("body")] })
        return SHA256.hash(data:Data(material.utf8)).map { String(format:"%02x",$0) }.joined()
    }

    func prompt() throws -> String {
        if entries.isEmpty { return "" }
        let notes = entries.map { ["scope":$0.string("scope"),"note":$0.string("body")] }
        return "Notes saved by the user for this conversation:\n" + (try encoded(notes)) + "\n\n"
    }
}

extension Workspace {
    private static let memoryQuery = """
        SELECT m.id,m.body,m.enabled,m.projectId,m.threadId,m.updated,
               CASE WHEN m.threadId IS NOT NULL THEN 'thread' WHEN m.projectId IS NOT NULL THEN 'project' ELSE 'personal' END AS scope,
               coalesce(t.title,p.name,'') AS ownerName
        FROM memories m LEFT JOIN projects p ON m.projectId=p.id LEFT JOIN threads t ON m.threadId=t.id
        """

    func memories() throws -> [Record] {
        try db.rows(Self.memoryQuery + " ORDER BY m.updated DESC, m.id")
    }

    func turnMemories(_ input: Record, project: String, thread: String) throws -> TurnMemories {
        if input["useMemory"] != nil && !input.flag("useMemory") { return TurnMemories([]) }
        let clause = """
             WHERE m.enabled=1 AND ((m.threadId IS NULL AND m.projectId IS NULL) OR m.projectId=? OR m.threadId=?)
             ORDER BY (m.threadId IS NOT NULL) DESC,(m.projectId IS NOT NULL) DESC,m.updated DESC,m.id
            """
        return try TurnMemories(db.rows(Self.memoryQuery + clause,[nullable(project),nullable(thread)]))
    }

    func previewMemories(_ input: Record) throws -> Record {
        let tid = input.string("threadId")
        let project = tid.isEmpty ? input.string("projectId") : try db.first("SELECT projectId FROM threads WHERE id=?",[tid]).string("projectId")
        let selection = try turnMemories(input,project:project,thread:tid)
        return ["entries":selection.entries,"skipped":selection.skipped]
    }

    @discardableResult
    func saveMemory(_ input: Record) throws -> String {
        let body = try input.required("body","请填写要记住的内容。")
        guard body.count <= 1200 else { throw DeskError("每条记忆最多可保存 1200 个字符。") }
        let owner = input.string("ownerId")
        var project: Any = NSNull(), thread: Any = NSNull()
        switch input.string("scope") {
        case "personal": break
        case "project": project = try db.first("SELECT id FROM projects WHERE id=?",[owner]).string("id")
        case "thread": thread = try db.first("SELECT id FROM threads WHERE id=?",[owner]).string("id")
        default: throw DeskError("请选择记忆的适用范围。")
        }
        let id = input.string("id")
        if !id.isEmpty {
            _ = try db.first("SELECT id FROM memories WHERE id=?",[id])
            try db.execute("UPDATE memories SET body=?,projectId=?,threadId=?,updated=? WHERE id=?",
                           [body,project,thread,timestamp(),id])
            return id
        }
        let newID = identifier()
        try db.execute("INSERT INTO memories(id,body,projectId,threadId,updated) VALUES(?,?,?,?,?)",
                       [newID,body,project,thread,timestamp()])
        return newID
    }
}
