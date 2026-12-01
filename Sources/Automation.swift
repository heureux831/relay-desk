import Foundation

extension Workspace {
    static func nextRun(cadence: String, clock: String, after now: Date = Date(), calendar: Calendar = .current) throws -> Date {
        let parts = clock.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, let hour = Int(parts[0]), let minute = Int(parts[1]),
              (0..<24).contains(hour), (0..<60).contains(minute), ["daily", "weekdays", "hourly"].contains(cadence) else {
            throw DeskError("请设置有效的执行时间。")
        }
        var matching = DateComponents()
        matching.minute = minute
        matching.second = 0
        if cadence != "hourly" { matching.hour = hour }
        var cursor = now
        while let date = calendar.nextDate(after: cursor, matching: matching, matchingPolicy: .nextTime) {
            let weekday = calendar.component(.weekday, from: date)
            if cadence != "weekdays" || (2...6).contains(weekday) { return date }
            cursor = date
        }
        throw DeskError("无法计算下次执行时间。")
    }

    func saveTask(_ input: Record) throws {
        let name = try input.required("name", "请填写任务名称。")
        let prompt = try input.required("prompt", "请填写任务指令。")
        let profile = try db.first("SELECT adapter FROM harnesses WHERE id=?", [input.string("harnessId")])
        try LaunchPlan.validate(adapter: profile.string("adapter"), permission: input.string("permission"))
        _ = try projectFolder(input.string("projectId"))
        let next = try Self.nextRun(cadence: input.string("cadence"), clock: input.string("clock"))
        let id = input.string("id").isEmpty ? identifier() : input.string("id")
        try db.execute("""
            INSERT INTO tasks(id,name,prompt,projectId,harnessId,permission,cadence,clock,enabled,nextAt)
            VALUES(?,?,?,?,?,?,?,?,1,?) ON CONFLICT(id) DO UPDATE SET name=excluded.name,prompt=excluded.prompt,
              projectId=excluded.projectId,harnessId=excluded.harnessId,permission=excluded.permission,
              cadence=excluded.cadence,clock=excluded.clock,nextAt=excluded.nextAt
            """, [id, name, prompt, nullable(input.string("projectId")), input.string("harnessId"),
                  input.string("permission"), input.string("cadence"), input.string("clock"), next.timeIntervalSince1970])
    }

    func toggleTask(_ input: Record) throws {
        let task = try db.first("SELECT * FROM tasks WHERE id=?", [input.string("id")])
        try db.transaction {
            if input.flag("enabled") { try advance(task) }
            try db.execute("UPDATE tasks SET enabled=? WHERE id=?", [input.flag("enabled"), task.string("id")])
        }
    }

    func advance(_ task: Record) throws {
        let next = try Self.nextRun(cadence: task.string("cadence"), clock: task.string("clock"))
        try db.execute("UPDATE tasks SET nextAt=? WHERE id=?", [next.timeIntervalSince1970, task.string("id")])
    }

    @discardableResult
    func runTask(_ id: String, scheduled: Bool = false) throws -> String {
        let task = try db.first("SELECT * FROM tasks WHERE id=?", [id])
        let last = task.string("lastThreadId")
        let pending = try db.rows("SELECT id FROM messages WHERE threadId=? AND status='running' LIMIT 1", [last])
        guard pending.isEmpty else { throw DeskError("此任务仍在运行。") }
        let next = scheduled ? try Self.nextRun(cadence: task.string("cadence"), clock: task.string("clock")).timeIntervalSince1970 : nil
        return try send(["text": task.string("prompt"), "projectId": task.string("projectId"),
                         "harnessId": task.string("harnessId"), "permission": task.string("permission")],
                        task: task, nextAt: next)
    }

    func tick() {
        do {
            let due = try db.rows("SELECT * FROM tasks WHERE enabled=1 AND nextAt<=? ORDER BY nextAt", [timestamp()])
            for task in due {
                do { try runTask(task.string("id"), scheduled: true) }
                catch {
                    try db.transaction {
                        try advance(task)
                        try db.execute("UPDATE tasks SET lastError=? WHERE id=?", [error.localizedDescription, task.string("id")])
                    }
                    notify?("state", [:])
                }
            }
        } catch { notify?("notice", ["message": error.localizedDescription]) }
    }
}
