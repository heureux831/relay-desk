import Foundation
import SQLite3

func expect(_ value: @autoclosure () throws -> Bool, _ label: String) throws {
    if try !value() { throw DeskError("Agent 测试失败 \(label)") }
}
func rejected(_ block: () throws -> Void) -> Bool { do { try block(); return false } catch { return true } }
let resource = URL(fileURLWithPath: CommandLine.arguments[1])
let root = FileManager.default.temporaryDirectory.appendingPathComponent("agents-" + identifier())
try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: root) }
var db: OpaquePointer?
precondition(sqlite3_open(root.appendingPathComponent("workspace.sqlite3").path,&db) == SQLITE_OK)
let oldSchema = """
 CREATE TABLE harnesses(id TEXT PRIMARY KEY,name TEXT,adapter TEXT,executable TEXT,model TEXT,arguments TEXT);
 INSERT INTO harnesses VALUES('codex','旧 Codex','codex','codex','','[]');
 CREATE TABLE threads(id TEXT PRIMARY KEY,projectId TEXT,title TEXT,harnessId TEXT,permission TEXT,updated REAL,sessionId TEXT,sessionKey TEXT);
 INSERT INTO threads VALUES('old',NULL,'历史会话','codex','read',0,'','');
 """
precondition(sqlite3_exec(db,oldSchema,nil,nil,nil) == SQLITE_OK)
sqlite3_close(db)
var savedId = ""
do {
    let desk = try Workspace(root:root,resources:resource,home:root)
    let edit: Record = ["defaultAgentId":"base:codex","permission":"edit"]
    var mention = edit; mention["recipientId"] = "base:codex"
    let mentioned = try desk.route(mention,previous:[:])
    try expect(mentioned.mode == "read" && mentioned.defaultMode == "edit","显式 @ 基础 Agent 使用输入框所示本轮模式")
    try expect(try desk.route(edit,previous:[:]).mode == "edit","普通消息保留对话默认模式")
    try expect(try desk.thread("old").string("defaultAgentId") == "base:codex","旧会话")
    try expect(try !desk.thread("old").flag("pinned"),"旧会话默认保持未置顶")
    try expect(try desk.thread("old").threadModels().isEmpty,"旧会话继承工具模型")
    let cache = root.appendingPathComponent("codex-catalog")
    try FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
    setenv("CODEX_HOME",cache.path,1)
    let url = cache.appendingPathComponent("models_cache.json")
    try Data("""
        {"models":[{"slug":"visible","display_name":"Visible Model","visibility":"list"},
                   {"slug":"hidden","visibility":"hide"},{"slug":"visible","visibility":"list"}]}
        """.utf8).write(to:url)
    let models = try desk.modelOptions("codex")
    try expect(models.map { $0["id"] } == ["visible"] && models.first?["name"] == "Visible Model","Codex 读取本机可见模型并去重")
    try Data("broken".utf8).write(to:url)
    for adapter in Adapter.allCases where adapter != .stdio {
        try expect(try !desk.modelOptions(adapter.rawValue).isEmpty,"没有本机目录时也可选择模型")
    }
    try expect(try modelID("  local/model:latest  ") == "local/model:latest","保留原生模型 ID")
    for invalid: Any in [42, "a\nb", "--help", "x\0y"] {
        try expect(rejected { _ = try desk.route(edit.merging(["model":invalid]) { _, b in b },previous:[:]) },"拒绝无效模型参数")
    }
    try expect(rejected { _ = try desk.route(["defaultAgentId":"base:codex","model":"sonnet","modelProfileId":"claude"],previous:[:]) },"拒绝接收工具已变化的选择")
    try expect(try desk.agents().filter { $0.flag("builtin") }.count == 6,"基础 Agent")
    try desk.saveHarness(["id":"other","name":"第二份 Claude","adapter":"claude","executable":"claude"])
    try expect(try desk.agents().contains { $0.string("id") == "base:other" },"每个配置")
    var draft = try desk.agentDraft(["description":"负责后端 API 设计与数据库迁移的后端开发","harnessId":"other"])
    try expect(draft.string("name") == "后端开发" && draft.string("approval") == "confirm","草案")
    draft["tools"] = ["Read"]; savedId = try desk.saveAgent(draft)
    draft["id"] = savedId; draft["name"] = "数据工程师"
    try expect(try desk.saveAgent(draft) == savedId,"改名保留 ID")
    try desk.toggleAgent(["id":savedId,"enabled":false])
    draft["tools"] = ["Bash"]
    try expect(rejected { _ = try desk.saveAgent(draft) },"拒绝不支持的工具")
    draft["tools"] = ["Read"]; draft["harnessId"] = "codex"
    try expect(rejected { _ = try desk.saveAgent(draft) },"拒绝沙箱协议逐工具限制")
    try expect(rejected { try desk.toggleAgent(["id":"base:codex","enabled":false]) },"基础 Agent")
    try desk.saveHarness(["id":"archived","name":"历史配置","adapter":"stdio","executable":"/bin/cat"])
    try desk.db.execute("INSERT INTO threads(id,title,harnessId,defaultAgentId,permission,updated) VALUES('archive-thread','旧协议会话','archived','base:archived','own',0)")
    try desk.db.execute("UPDATE harnesses SET adapter='retired' WHERE id='archived'")
    let archived = try (desk.state()["harnesses"] as! [Record]).first { $0.string("id") == "archived" }!
    try expect(!archived.flag("available"),"无法识别的协议禁止执行，即使命令存在")
    try expect(rejected { _ = try desk.agentDraft(["description":"审阅","harnessId":"archived"]) },"未知协议的任命草案")
    try expect(rejected { _ = try desk.saveAgent(["name":"审阅","remit":"检查记录","harnessId":"archived"]) },"未知协议的任命")
    for (home,recipient) in [("archived","codex"),("codex","archived"),("archived","archived")] {
        try expect(rejected { _ = try desk.submitTurn(["text":"检查","defaultAgentId":"base:" + home,"recipientId":"base:" + recipient]) },"默认或临时工具协议无法识别")
    }
    try expect(rejected { _ = try desk.submitTurn(["threadId":"archive-thread","text":"继续"]) },"老会话报告不可用协议")
    try expect(try desk.db.rows("SELECT id FROM threads").count == 2 && desk.thread("archive-thread").string("title") == "旧协议会话","历史可读且无多余会话")
}
do {
    let desk = try Workspace(root:root,resources:resource,home:root)
    let row = try desk.agents().first { $0.string("id") == savedId }!
    try expect(row.string("name") == "数据工程师" && !row.flag("enabled") && row["tools"] as? [String] == ["Read"],"重启")
    try desk.toggleAgent(["id":savedId,"enabled":true])
    try expect(try desk.agents().first { $0.string("id") == savedId }!.flag("enabled"),"重新启用")
}
print("PASS  unit · 岗位草案和工具能力校验")
print("PASS  integration · 旧库迁移、基础 Agent、任命、编辑、停用和重启恢复")
