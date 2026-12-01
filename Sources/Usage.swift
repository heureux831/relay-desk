import Foundation

extension Workspace {
    func saveMetrics(_ values: RunMeter.Values, id: Int64) throws {
        let fields = ["inputTokens","outputTokens","cacheRead","cacheWrite","reportedUSD"]
        let args: [Any] = fields.map { values[$0] as Any? ?? NSNull() }
        try db.execute("UPDATE runs SET inputTokens=?,outputTokens=?,cacheRead=?,cacheWrite=?,reportedUSD=? WHERE messageId=?",args + [id])
    }

    private var runJoin: String { """
        FROM runs r JOIN messages m ON m.id=r.messageId JOIN threads t ON t.id=m.threadId
        LEFT JOIN projects p ON p.id=t.projectId
        """ }
    private var runFields: String { """
        r.*,m.threadId,m.status,m.harness,m.harnessId,m.agentName,m.agentId,m.permission,
        t.title,t.projectId,p.name AS projectName
        """ }

    func usage(_ input: Record) throws -> Record {
        var conditions = ["1=1"], params: [Any] = []
        for (key,column) in [("harnessId","m.harnessId"),("agentId","m.agentId"),("threadId","m.threadId"),("projectId","t.projectId")] {
            if let value = input.string(key).nonempty {
                if key == "projectId" && value == "@solo" { conditions.append("t.projectId IS NULL") }
                else { conditions.append(column + "=?"); params.append(value) }
            }
        }
        for (key,condition) in [("from","r.started>=?"),("until","r.started<?")] {
            if let time = input[key] as? NSNumber { conditions.append(condition); params.append(time) }
        }
        let clause = runJoin + " WHERE " + conditions.joined(separator:" AND ")
        let metrics = ["elapsed","inputTokens","outputTokens","cacheRead","cacheWrite","reportedUSD"]
        let aggregate = metrics.map { "SUM(r.\($0)) AS \($0), COUNT(r.\($0)) AS \($0)Count" }.joined(separator:",")
        let summary = try db.first("SELECT COUNT(*) AS runCount," + aggregate + " " + clause, params)
        let offset = max(0,(input["offset"] as? NSNumber)?.intValue ?? 0)
        let rows = try db.rows("SELECT " + runFields + " " + clause + " ORDER BY r.started DESC,r.messageId DESC LIMIT 50 OFFSET ?",params + [offset])
        return ["summary":summary,"runs":rows]
    }
    func runDetail(_ input: Record) throws -> Record {
        guard let id = Int64(input.string("id")) ?? (input["id"] as? Int64) else { throw DeskError("请选择一次运行。") }
        return try db.first("SELECT " + runFields + ",m.agentSnapshot,m.error " + runJoin + " WHERE r.messageId=?",[id])
    }
}
