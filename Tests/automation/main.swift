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
let atSlot = try Workspace.nextRun(cadence:"daily",clock:"09:00",after:next,calendar:cal)
try check(cal.dateComponents([.day],from:next,to:atSlot).day == 1,"恰在执行时刻应取下一个时段")
cal.timeZone = TimeZone(identifier:"America/New_York")!
let beforeGap = cal.date(from:DateComponents(year:2024,month:3,day:9,hour:12))!
let afterGap = try Workspace.nextRun(cadence:"daily",clock:"02:30",after:beforeGap,calendar:cal)
try check(cal.component(.day,from:afterGap) == 10 && cal.component(.hour,from:afterGap) == 3,"春季跳时取下一可用本地时间")
let beforeRepeat = cal.date(from:DateComponents(year:2024,month:11,day:2,hour:12))!
let firstFall = try Workspace.nextRun(cadence:"daily",clock:"01:30",after:beforeRepeat,calendar:cal)
let nextFall = try Workspace.nextRun(cadence:"daily",clock:"01:30",after:firstFall,calendar:cal)
try check(cal.component(.day,from:firstFall) == 3 && cal.component(.day,from:nextFall) == 4,"秋季重复时刻每天只安排一次")

var schedule: Record = ["id":"broken","name":"旧日程","prompt":"运行","harnessId":"echo","permission":"own","cadence":"daily","clock":"09:15"]
try desk.saveTask(schedule)
try desk.db.execute("UPDATE tasks SET clock='25:72',nextAt=0 WHERE id='broken'")
try desk.saveHarness(["id":"archive","name":"历史配置","adapter":"stdio","executable":"/bin/cat"])
var archived = schedule; archived["id"] = "old-tool"; archived["harnessId"] = "archive"
try desk.saveTask(archived)
try desk.db.execute("UPDATE harnesses SET adapter='retired' WHERE id='archive'")
try desk.db.execute("UPDATE tasks SET nextAt=0.5 WHERE id='old-tool'")
schedule["id"] = "healthy"; schedule["name"] = "有效日程"
try desk.saveTask(schedule); try desk.db.execute("UPDATE tasks SET nextAt=1 WHERE id='healthy'")
desk.tick(); desk.tick()
let healthy = try desk.db.first("SELECT lastThreadId FROM tasks WHERE id='healthy'").string("lastThreadId")
guard !healthy.isEmpty else { print("FAIL 无效日程阻塞了有效日程"); exit(1) }
try wait(healthy)
let oldTool = try desk.db.first("SELECT lastError,lastThreadId,nextAt FROM tasks WHERE id='old-tool'")
try check(oldTool.string("lastError").contains("协议") && oldTool.string("lastThreadId").isEmpty && (oldTool["nextAt"] as! Double)>timestamp(),"未知协议的任务只记录本次失败，不影响下一项")
let broken = try desk.db.first("SELECT enabled,lastError FROM tasks WHERE id='broken'")
try check(!broken.flag("enabled") && !broken.string("lastError").isEmpty,"损坏的日程暂停并可检查原因")
schedule["id"] = "broken"; schedule["name"] = "已修正"
try desk.saveTask(schedule); try desk.toggleTask(["id":"broken","enabled":true])
let repaired = try desk.db.first("SELECT enabled,nextAt,lastError FROM tasks WHERE id='broken'")
try check(repaired.flag("enabled") && (repaired["nextAt"] as! Double)>timestamp() && repaired.string("lastError").isEmpty,"修正时间后可继续调度")
print("PASS  unit · 日程计算越过周末")
print("PASS  integration · 到点执行、暂停和结果归档")
