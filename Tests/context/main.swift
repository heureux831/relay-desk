import Foundation

func check(_ value: @autoclosure () throws -> Bool, _ label: String) throws {
    if try !value() { throw DeskError("工作区边界测试失败 · \(label)") }
}

let safe: Int64 = 9_007_199_254_740_991
try check(webRowID(["id":safe],key:"id")["id"] as? Int64 == safe &&
          webRowID(["id":safe + 1],key:"id").string("id") == String(safe + 1) &&
          webRowID(["id":Int64.min],key:"id").string("id") == String(Int64.min),"可精确传入窗口的行号边界")
let files = FileManager.default
let root = files.temporaryDirectory.appendingPathComponent("relay-context-" + identifier())
defer { try? files.removeItem(at:root) }
let resources = URL(fileURLWithPath:CommandLine.arguments[1])
let folders = ["服务端","文档","共享资料","另一个目录"].map { root.appendingPathComponent($0,isDirectory:true) }
for folder in folders { try files.createDirectory(at:folder,withIntermediateDirectories:true) }
let paths = folders.map { $0.resolvingSymlinksInPath().path }
let stateDir = root.appendingPathComponent("data")
var appID = "", docsID = "", threadID = "", movedNote = ""
do {
    let desk = try Workspace(root:stateDir,resources:resources,home:root)
    defer { desk.shutdown() }
    try check(try desk.preferences()["sendKey"] == "enter" && desk.preferences()["newTool"] == "","旧工作区的初始偏好")
    try check(try desk.preferences()["appearance"] == "system" && desk.preferences()["density"] == "standard","默认采用系统外观和标准间距")
    for (key,value) in [("sendKey","unknown"),("newTool","missing"),("appearance","auto"),("density","narrow"),("invalid","enter")] {
        try check((try? desk.perform("preference.set",input:["key":key,"value":value])) == nil,"无效设置被拒绝")
    }
    _ = try desk.perform("preference.set",input:["key":"sendKey","value":"multiline"])
    _ = try desk.perform("preference.set",input:["key":"newTool","value":"gemini"])
    _ = try desk.perform("preference.set",input:["key":"appearance","value":"dark"])
    _ = try desk.perform("preference.set",input:["key":"density","value":"compact"])
    appID = try desk.addProject([folders[0],folders[2],folders[1]])
    docsID = try desk.addProject([folders[1],folders[2]])
    let groups = try desk.state()["projects"] as! [Record]
    try check(groups.map { $0.string("id") } == [docsID,appID] &&
              groups[0]["folders"] as? [String] == [paths[1],paths[2]] &&
              groups[1]["folders"] as? [String] == [paths[0],paths[2],paths[1]],"两个项目共享目录时各自的主目录与顺序")
    try check((try? desk.changeProjectFolder(["id":appID,"path":paths[1]],makePrimary:true)) == nil &&
              desk.projectPaths(appID) == [paths[0],paths[2],paths[1]],"主目录冲突整批回滚")
    try files.moveItem(at:folders[2],to:root.appendingPathComponent("暂时离线"))
    try check((try? desk.submitTurn(["projectId":appID,"harnessId":"codex","text":"读取项目说明"])) == nil &&
              desk.db.rows("SELECT id FROM threads").isEmpty,"使用多目录的请求在启动前报告离线目录")
    try desk.saveHarness(["id":"echo","adapter":"stdio","executable":"/bin/cat","name":"本地回显"])
    threadID = try desk.send(["projectId":appID,"harnessId":"echo","text":"仅使用主目录"])
    let timeout = Date().addingTimeInterval(5)
    while try (desk.thread(threadID)["messages"] as! [Record]).last?.string("status") == "running" {
        guard Date() < timeout else { throw DeskError("本地会话未完成") }
        _ = RunLoop.main.run(mode:.default,before:Date().addingTimeInterval(0.02))
    }
    try check(try (desk.thread(threadID)["messages"] as! [Record]).last?.string("body") == "仅使用主目录","单目录编程工具继续使用主目录")
    let before = try desk.db.first("SELECT updated FROM threads WHERE id=?",[threadID])["updated"] as! Double
    let longTitle = String(repeating:"页",count:120)
    _ = try desk.perform("thread.rename",input:["id":threadID,"title":" " + longTitle + " "])
    for bad in ["  ",longTitle+"尾","第一行\n第二行"] {
        try check((try? desk.perform("thread.rename",input:["id":threadID,"title":bad])) == nil,"拒绝无效标题")
    }
    for bad: Record in [["id":"missing","pinned":true],["id":threadID,"pinned":"true"]] {
        try check((try? desk.perform("thread.pin",input:bad)) == nil,"无效的置顶请求")
    }
    _ = try desk.perform("thread.pin",input:["id":threadID,"pinned":true])
    _ = try desk.perform("thread.pin",input:["id":threadID,"pinned":true])
    try check(try desk.search(longTitle).first?.string("id") == threadID && desk.db.first("SELECT updated FROM threads WHERE id=?",[threadID])["updated"] as? Double == before,"重命名可搜索，整理侧栏保留原活动时间")
    try desk.changeProjectFolder(["id":appID,"path":paths[2]],makePrimary:false)
    try desk.attachFolders([folders[3]],to:appID)
    try files.moveItem(at:folders[0],to:root.appendingPathComponent("原目录已移动"))
    try desk.changeProjectFolder(["id":appID,"path":paths[3]],makePrimary:true)
    try desk.changeProjectFolder(["id":appID,"path":paths[0]],makePrimary:false)
    try check(try desk.projectPaths(appID) == [paths[3],paths[1]] && desk.thread(threadID).string("projectId") == appID,"主目录离线后重新指定仍保留对话归属")

    func preview(_ input: Record) throws -> [String] {
        let result = try desk.perform("memory.preview",input:input) as! Record
        return (result["entries"] as! [Record]).map { $0.string("id") }
    }
    let own = try desk.saveMemory(["scope":"personal","body":"保留命令原文"])
    movedNote = try desk.saveMemory(["scope":"project","ownerId":appID,"body":"接口约定"])
    let local = try desk.saveMemory(["scope":"thread","ownerId":threadID,"body":"本次检查清单"])
    try check(try preview(["threadId":threadID,"projectId":docsID]) == [local,movedNote,own],"已有会话根据实际归属预览")
    _ = try desk.perform("memory.toggle",input:["id":movedNote,"enabled":false])
    _ = try desk.perform("memory.save",input:["id":movedNote,"scope":"project","ownerId":docsID,"body":"文档约定"])
    try check(try preview(["projectId":docsID]) == [own],"调整范围时保留暂停状态")
    _ = try desk.perform("memory.toggle",input:["id":movedNote,"enabled":true])
    try check(try preview(["projectId":docsID]) == [movedNote,own] && preview(["threadId":threadID]) == [local,own],"恢复后只在新范围可见")
    _ = try desk.perform("memory.delete",input:["id":local])
    try check(try preview(["threadId":threadID]) == [own] && preview(["useMemory":false]).isEmpty,"删除和单轮关闭立即反映在预览中")
    for number in 0..<6 {
        _ = try desk.saveMemory(["scope":"thread","ownerId":threadID,"body":String(repeating:String(number),count:1200)])
    }
    let budget = try desk.previewMemories(["threadId":threadID])
    let entries = budget["entries"] as! [Record]
    try check(entries.count == 5 && entries.allSatisfy { $0.string("scope") == "thread" && $0.string("body").count == 1200 } &&
              budget["skipped"] as? Int == 2,"6000 字满额，条目保持完整并计数")
}
let restored = try Workspace(root:stateDir,resources:resources,home:root)
try check(try restored.thread(threadID).flag("pinned") && restored.thread(threadID).string("title").count == 120,"重启后的置顶和对话标题")
try check(try restored.preferences()["sendKey"] == "multiline" && restored.preferences()["newTool"] == "gemini","设置跨重启恢复")
try check(try restored.preferences()["appearance"] == "dark" && restored.preferences()["density"] == "compact","外观偏好跨重启恢复")
try check(try restored.projectPaths(appID) == [paths[3],paths[1]] && restored.thread(threadID).string("projectId") == appID,"重启后的路径及历史")
let memory = try restored.memories().first { $0.string("id") == movedNote }
try check(memory?.string("projectId") == docsID && memory?.flag("enabled") == true,"重启后的记忆所有者与状态")
print("PASS  项目目录 · 共享、主目录冲突、离线及恢复")
print("PASS  记忆 · 满额、跨范围移动、暂停恢复、删除及重启")
