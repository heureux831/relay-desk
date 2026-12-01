import Foundation

func check(_ condition: @autoclosure () throws -> Bool, _ label: String) throws {
    if try !condition() { throw DeskError(label) }
}
let base = FileManager.default.temporaryDirectory.appendingPathComponent("relay-tasks-" + identifier())
let resources = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let desk = try Workspace(root: base, resources: resources, home: base)
defer { desk.shutdown(); try? FileManager.default.removeItem(at: base) }
let pid = try desk.addProject(base)
try desk.saveHarness(["id":"echo", "name":"echo", "adapter":"stdio", "executable":"/bin/cat"])
func wait(_ id: String) throws {
    let end = Date().addingTimeInterval(5)
    while (try desk.thread(id)["messages"] as! [Record]).last?.string("status") == "running" {
        guard Date() < end else { throw DeskError("任务未按时完成") }
        _ = RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.02))
    }
}
try desk.saveMemory(["scope":"project","ownerId":pid,"body":"日程的项目约定"])
try desk.saveTask(["name": "日常检查", "prompt": "自动记录", "projectId": pid, "harnessId": "echo",
                   "permission": "own", "cadence": "weekdays", "clock": "09:00"])
let task = try desk.db.first("SELECT * FROM tasks")
try desk.db.execute("UPDATE tasks SET nextAt=0")
desk.tick(); desk.tick()
let taskThread = try desk.db.first("SELECT * FROM tasks").string("lastThreadId")
try wait(taskThread)
let taskAnswer = try (desk.thread(taskThread)["messages"] as! [Record]).last!.string("body")
try check(taskAnswer.contains("日程的项目约定"),"定时任务继承项目记忆")
try check(try desk.thread(taskThread).string("projectId") == pid &&
          desk.db.rows("SELECT id FROM threads WHERE title='日常检查'").count == 1, "到点执行只生成一次项目会话")
try desk.toggleTask(["id": task.string("id"), "enabled": false])
try desk.db.execute("UPDATE tasks SET nextAt=0")
desk.tick()
try check(try desk.db.rows("SELECT id FROM threads WHERE title='日常检查'").count == 1, "暂停日程")
var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(secondsFromGMT: 0)!
let friday = cal.date(from: DateComponents(year: 2026, month: 12, day: 4, hour: 17))!
let next = try Workspace.nextRun(cadence: "weekdays", clock: "09:00", after: friday, calendar: cal)
try check(cal.component(.day, from: next) == 7 && cal.component(.hour, from: next) == 9, "工作日越过周末")
print("PASS  unit · 日程计算越过周末")
print("PASS  integration · 到点执行、暂停和结果归档")
