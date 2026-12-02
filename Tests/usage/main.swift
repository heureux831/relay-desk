import Foundation

func verify(_ condition: @autoclosure () throws -> Bool, _ label: String) throws {
    if try !condition() { throw DeskError("用量测试失败 \(label)") }
}
var transcript = RunTranscript(adapter:"codex")
let final = try encoded(["type":"turn.completed","usage":["input_tokens":18,"output_tokens":4,"cached_input_tokens":0]] as Record)
for _ in 0..<100 { transcript.receive(final) }
try verify(transcript.meter.values == ["inputTokens":18,"outputTokens":4,"cacheRead":0],"重复终态与明确的零")
var steps = RunMeter()
func step(_ id: String, _ tokens: Record) { steps.consume(adapter:"opencode",event:["type":"step_finish","part":["id":id,"tokens":tokens,"cost":0.125] as Record]) }
let buckets: Record = ["input":7,"output":3,"cache":["read":2,"write":0]]
step("a",buckets); step("a",buckets); step("b",["input":9,"output":2])
try verify(steps.values == ["inputTokens":16,"outputTokens":5,"reportedUSD":0.25],"步骤去重与缺失指标")
var meter = RunMeter()
let copilotSummary: Record = ["type":"result","usage":["premiumRequests":0,"totalApiDurationMs":2,
                                                       "sessionDurationMs":96,"codeChanges":["linesAdded":0]] as Record]
meter.consume(adapter:"copilot",event:copilotSummary)
try verify(meter.values.isEmpty,"Copilot 自带模型端点的运行摘要可以省略 Token 和金额")
meter.consume(adapter:"copilot",event:["type":"assistant.usage","id":"1","data":["cost":5,"inputTokens":10,"cacheWriteTokens":0]])
meter.consume(adapter:"copilot",event:copilotSummary)
try verify(meter.values["reportedUSD"] == nil && meter.values["inputTokens"] == 10,"Copilot 的乘数不是美元")
var claude = RunMeter()
claude.consume(adapter:"claude",event:["type":"result","usage":["input_tokens":true,"output_tokens":-1,"cache_read_input_tokens":2],"total_cost_usd":0.01] as Record)
try verify(claude.values == ["cacheRead":2,"reportedUSD":0.01],"未提供与无效数值")
let root = FileManager.default.temporaryDirectory.appendingPathComponent("usage-" + identifier())
let resources = URL(fileURLWithPath:CommandLine.arguments[1])
defer { try? FileManager.default.removeItem(at: root) }
var tid = "", projectID = "", runID: Int64 = 0
do {
    let desk = try Workspace(root:root,resources:resources,home:root)
    try desk.saveHarness(["id":"cat","name":"Echo","adapter":"stdio","executable":"/bin/cat"])
    projectID = try desk.addProject(root)
    tid = try desk.send(["text":"one","defaultAgentId":"base:cat","projectId":projectID])
    func done(_ id: String) throws {
        let deadline = Date().addingTimeInterval(4)
        while (try desk.thread(id)["messages"] as! [Record]).last!.string("status") == "running" {
            guard Date() < deadline else { throw DeskError("超时") }
            _ = RunLoop.main.run(mode:.default,before:Date().addingTimeInterval(0.02))
        }
    }
    try done(tid)
    runID = try desk.db.first("SELECT messageId FROM runs")["messageId"] as! Int64
    try desk.saveMetrics(transcript.meter.values,id:runID)
    try desk.saveMetrics(transcript.meter.values,id:runID)
    try desk.send(["threadId":tid,"text":"retry"]); try done(tid)
    let solo = try desk.send(["text":"solo","defaultAgentId":"base:cat"]); try done(solo)
    let summary = try desk.usage(["threadId":tid,"projectId":projectID,"agentId":"base:cat","harnessId":"cat","from":0])["summary"] as! Record
    try verify(summary["runCount"] as? Int64 == 2 && summary["inputTokens"] as? Int64 == 18 && summary["inputTokensCount"] as? Int64 == 1,"重试、过滤与计量覆盖率")
    try verify((try desk.usage(["projectId":"@solo"])["runs"] as! [Record]).count == 1,"独立对话")
    try verify((try desk.usage(["until":1])["runs"] as! [Record]).isEmpty,"日期范围")
    try verify((try desk.runDetail(["id":runID])["elapsed"] as? Double ?? -1) >= 0,"记录耗时")
}
do {
    let desk = try Workspace(root:root,resources:resources,home:root)
    let rows = try desk.usage([:])["runs"] as! [Record]
    try verify(rows.count == 3 && (try desk.runDetail(["id":runID])["inputTokens"] as? Int64) == 18,"重启幂等")
    try desk.db.transaction {
        for _ in 0..<52 {
            try desk.db.execute("INSERT INTO messages(threadId,role,body,status,harness,permission,skills,created) VALUES(?,'assistant','历史回复','done','Echo','own','[]',2000)",[tid])
            try desk.db.execute("INSERT INTO runs(messageId,started) VALUES(last_insert_rowid(),2000)")
        }
    }
    func page(_ offset: Int, _ end: Int = 2001) throws -> [Int64] {
        let batch = try desk.usage(["threadId":tid,"from":2000,"until":end,"offset":offset])
        return (batch["runs"] as! [Record]).map { $0["messageId"] as! Int64 }
    }
    let first = try page(-1), second = try page(50), ids = first + second
    try verify(first.count == 50 && second.count == 2 && Set(ids).count == 52 && ids == ids.sorted(by:>),"相同时间戳跨两页稳定，无重复或遗漏")
    try verify(try page(52).isEmpty && page(0,2000).isEmpty,"空页与起止时间重合的半开区间")

}
print("PASS  unit · 终态和逐步 CLI 用量、缺失字段、重复事件、费用单位")
print("PASS  integration · 单次运行计量、五维筛选、重试、钻取、重启")
