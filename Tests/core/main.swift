import Darwin
import Foundation

func check(_ condition: @autoclosure () throws -> Bool, _ label: String) throws {
    if try !condition() { throw DeskError("检查失败：\(label)") }
}

func until(_ check: () throws -> Bool) throws {
    let limit = Date().addingTimeInterval(8)
    while try !check() {
        guard Date() < limit else { throw DeskError("等待 CLI 超时。") }
        _ = RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.02))
    }
}

let fixture = #"""
#!/usr/bin/python3
import json, os, sys, time
from pathlib import Path
base = Path(__file__).parent
prompt = sys.stdin.read()
with (base / 'calls.jsonl').open('a') as f:
    f.write(json.dumps(dict(args=sys.argv[1:], prompt=prompt, cwd=os.getcwd())) + '\n')
def emit(**event):
    print(json.dumps(event), flush=True)
if 'WAIT_FOR_STOP' in prompt:
    print('working', flush=True)
    time.sleep(60)
elif 'PARTIAL_THEN_FAILED' in prompt:
    emit(type='thread.started', thread_id='partial-session')
    emit(type='item.completed', item={'type':'agent_message','text':'部分响应'})
    emit(type='turn.failed', error={})
elif 'FAIL_THIS_TURN' in prompt:
    emit(type='turn.failed', error={'message':'fixture failure'})
    sys.exit(2)
elif Path(__file__).name == 'mock-codex':
    emit(type='thread.started', thread_id='846fe441-2b4d-4ba8-8baf-e93720cbf5a4')
    emit(type='item.started', item={'type':'command_execution','command':'fixture command'})
    emit(type='item.completed', item={'type':'agent_message','text':'第一轮输出 · NeedleToken'})
    emit(type='turn.completed')
elif Path(__file__).name == 'mock-claude':
    emit(type='system', session_id='ceeb8697-e57a-45a2-9026-0647fb2f85cd')
    emit(type='stream_event', event={'type':'content_block_delta','delta':{'type':'text_delta','text':'部分'}})
    emit(type='assistant', message={'content':[{'type':'text','text':'完整回复'}]})
    emit(type='result', subtype='success', result='完整回复')
else:
    os.write(1, b'\xe4')
    time.sleep(.12)
    os.write(1, b'\xb8\xad\xe6\x96\x87')
"""#

func exercise(_ base: URL, resources: URL) throws {
    let manager = FileManager.default
    let root = base.appendingPathComponent("data")
    let desk = try Workspace(root: root, resources: resources, home: base)
    func wait(_ id: String) throws -> Record {
        try until { (try desk.thread(id)["messages"] as! [Record]).last!.string("status") != "running" }
        return (try desk.thread(id)["messages"] as! [Record]).last!
    }
    func lastCall() throws -> Record {
        let data = try String(contentsOf: base.appendingPathComponent("calls.jsonl"), encoding: .utf8)
        return try JSONSerialization.jsonObject(with: Data(data.split(separator: "\n").last!.utf8)) as! Record
    }
    func sentModel() throws -> String? {
        let args = try lastCall()["args"] as! [String]
        guard let index = args.firstIndex(of:"--model") else { return nil }
        return args[index + 1]
    }
    let project = base.appendingPathComponent("工程 with spaces")
    try manager.createDirectory(at: project, withIntermediateDirectories: true)
    let pid = try desk.addProject(project)
    try check(try desk.addProject(project) == pid, "重复添加同一项目")
    for adapter in ["codex","claude","stdio"] {
        let exe = base.appendingPathComponent("mock-" + adapter)
        try fixture.write(to: exe, atomically: true, encoding: .utf8)
        try manager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: exe.path)
        try desk.saveHarness(["id": adapter, "name": adapter, "adapter": adapter, "executable": exe.path,
                              "arguments": ["two words", "$literal"], "model": adapter == "codex" ? "sample-model" : ""])
    }
    let personal = base.appendingPathComponent(".agents/skills/personal")
    try manager.createDirectory(at: personal, withIntermediateDirectories: true)
    try "personal".write(to: personal.appendingPathComponent("SKILL.md"), atomically: true, encoding: .utf8)
    let projectSkill = project.appendingPathComponent(".claude/skills/custom")
    try manager.createDirectory(at: projectSkill, withIntermediateDirectories: true)
    try "---\nname: custom-project\ndescription: >\n  Project context.\n---\nPROJECT_SKILL_TEXT".write(
        to: projectSkill.appendingPathComponent("SKILL.md"), atomically: true, encoding: .utf8)
    let ownSkill = try desk.skills(project: pid).first { $0.name == "custom-project" }!
    try check(ownSkill.detail == "Project context.", "Skill 多行元数据")
    let scope = try desk.skills(project: "")
    try check(scope.contains(where: { $0.name == "personal" }) && !scope.contains(where: { $0.name == "custom-project" }), "Skill 的目录范围")
    let kit = base.appendingPathComponent("pack/skills/imported")
    try manager.createDirectory(at: kit, withIntermediateDirectories: true)
    try "IMPORTED".write(to: kit.appendingPathComponent("SKILL.md"), atomically: true, encoding: .utf8)
    try desk.importPlugin(base.appendingPathComponent("pack"))
    let imported = try desk.db.first("SELECT id FROM plugins WHERE name='pack'").string("id")
    try check(try desk.skills(project: pid).contains { $0.name == "imported" }, "导入插件")
    try desk.togglePlugin(imported, enabled: false)
    try check(try !desk.skills(project: pid).contains { $0.name == "imported" }, "停用插件")
    var input: Record = ["text": "初始问题", "projectId": pid, "harnessId": "codex", "permission": "read", "skills": [ownSkill.url.path]]
    let thread = try desk.send(input)
    let answer = try wait(thread)
    let first = try lastCall()
    func sameDirectory(_ path: String, _ url: URL) -> Bool {
        var a = stat(), b = stat()
        return stat(path, &a) == 0 && stat(url.path, &b) == 0 && a.st_ino == b.st_ino && a.st_dev == b.st_dev
    }
    try check(sameDirectory(first.string("cwd"), project), "项目工作目录")
    try check(first.string("prompt").contains("PROJECT_SKILL_TEXT"), "Skill 注入")
    try check((first["args"] as! [String]).contains("read-only") && (answer["activity"] as! [String]) == ["fixture command"], "Codex 权限和活动")
    try check(try desk.search("needletoken").first?.string("id") == thread, "按回复正文搜索")
    input["threadId"] = thread; input["text"] = "继续"
    try desk.send(input); _ = try wait(thread)
    let resumed = try lastCall()
    try check((resumed["args"] as! [String]).contains("resume") && !resumed.string("prompt").contains("初始问题"), "同配置原生续聊")
    input["permission"] = "edit"
    try desk.send(input); _ = try wait(thread)
    let changed = try lastCall()
    try check(!(changed["args"] as! [String]).contains("resume") && (changed["args"] as! [String]).contains("workspace-write") &&
              changed.string("prompt").contains("NeedleToken"), "改变权限时从历史重建")
    input["harnessId"] = "claude"; input["skills"] = []; input["permission"] = "read"
    try desk.send(input); let claude = try wait(thread)
    let cross = try lastCall()
    try check(claude.string("body") == "完整回复" && cross.string("prompt").contains("初始问题") &&
              (cross["args"] as! [String]).contains("Read,Glob,Grep"), "跨编程工具上下文及 Claude 去重")
    try desk.send(input); _ = try wait(thread)
    try check((try lastCall()["args"] as! [String]).contains("--resume"), "Claude 原生续聊")
    let independent = try desk.send(["text": "独立", "harnessId": "stdio", "permission": "own"])
    try check(try wait(independent).string("body") == "中文", "标准输出跨字节流")
    let standard = try lastCall()
    try check(sameDirectory(standard.string("cwd"), root.appendingPathComponent("workspaces/" + independent)) &&
              (standard["args"] as! [String]) == ["two words", "$literal"], "独立目录及字面参数")
    do {
        try desk.send(["text": "test", "harnessId": "stdio", "permission": "read"])
        throw DeskError("未拦截错误权限")
    } catch let error as DeskError { try check(error.message.contains("不支持"), "拒绝不适用的权限") }
    var specialist = try desk.agentDraft(["description":"负责接口的后端开发","harnessId":"claude"])
    specialist["tools"] = ["Read"]
    let agent = try desk.saveAgent(specialist)
    let selfMention = try desk.send(["text":"核对项目说明","defaultAgentId":"base:codex","recipientId":"base:codex","permission":"edit"])
    let mentionedReply = try wait(selfMention), mentionedArgs = try lastCall()["args"] as! [String]
    try check(mentionedReply.string("permission") == "read" && mentionedArgs.contains("read-only") &&
        desk.thread(selfMention).string("permission") == "edit","显式派单、实际参数和持久化的默认权限")
    try desk.send(["threadId":selfMention,"text":"继续普通对话"]); _ = try wait(selfMention)
    try check((try lastCall()["args"] as! [String]).contains("workspace-write"),"下一轮恢复对话默认权限")
    let primary = try desk.send(["text":"new default","defaultAgentId":"base:codex","permission":"read"])
    _ = try wait(primary)
    try check(try sentModel() == "sample-model","新对话使用工具默认模型")
    do {
        let modelThread = try desk.send(["text":"模型选择首轮","harnessId":"codex","model":"tenant/model:v1"])
        let answer = try wait(modelThread)
        let snapshot = try JSONSerialization.jsonObject(with:Data(answer.string("agentSnapshot").utf8)) as! Record
        try check(try sentModel() == "tenant/model:v1" && snapshot.string("model") == "tenant/model:v1","首轮进程参数和模型快照")
        try desk.send(["text":"第二轮","threadId":modelThread]); _ = try wait(modelThread)
        try check(try sentModel() == "tenant/model:v1" && (lastCall()["args"] as! [String]).contains("resume"),"后续轮沿用选择和原生会话")
        try desk.send(["text":"换模型","threadId":modelThread,"model":"tenant/model:v2"]); _ = try wait(modelThread)
        let changed = try lastCall()
        try check(try sentModel() == "tenant/model:v2" && !(changed["args"] as! [String]).contains("resume") &&
                  changed.string("prompt").contains("模型选择首轮"),"切换模型重新启动并带上历史")
        try desk.send(["text":"临时派单","threadId":modelThread,"recipientId":"base:claude","model":"opus"]); _ = try wait(modelThread)
        try check(try sentModel() == "opus" && desk.thread(modelThread).threadModels() == ["codex":"tenant/model:v2","claude":"opus"],"会话按接收工具分别保存模型")
        try desk.send(["text":"恢复默认 Agent","threadId":modelThread]); _ = try wait(modelThread)
        try check(try sentModel() == "tenant/model:v2","派单结束恢复 Codex 模型")
        try desk.send(["text":"跟随工具默认","threadId":modelThread,"model":""]); _ = try wait(modelThread)
        try check(try sentModel() == "sample-model" && desk.thread(modelThread).threadModels() == ["claude":"opus"],"清除单个工具的选择")
        try desk.send(["text":"清除 Claude 模型","threadId":modelThread,"recipientId":"base:claude","model":""]); _ = try wait(modelThread)
        try check(try sentModel() == nil,"CLI 自行选择时省略 --model")
        let recent = try desk.modelOptions("codex").compactMap { $0["id"] }
        try check(recent.contains("tenant/model:v2") && Set(recent).count == recent.count && !recent.contains("opus"),"最近模型限于当前工具并去重")
        try check(try desk.thread(primary).threadModels().isEmpty && desk.modelOptions("stdio").isEmpty,"模型按会话隔离，自管命令没有候选")
        try check((try? desk.send(["text":"无效选择","harnessId":"stdio","permission":"own","model":"x"])) == nil,"自管命令拒绝指定模型")
        print("PASS  模型选择、实际 CLI 参数、原生续聊、切换回放、临时接收工具与恢复默认")
    }
    let order: Record = ["threadId":primary,"text":"inspect the fixture","recipientId":agent,"permission":"read"]
    func ticket() throws -> String { try (desk.submitTurn(order) as! Record).string("approvalId") }
    func refused(_ f: () throws -> Any) -> Bool { do { _ = try f(); return false } catch { return true } }
    let before = try desk.db.rows("SELECT id FROM messages WHERE threadId=?",[primary]).count
    let skillOrder: Record = ["text":"根据项目说明检查用词","defaultAgentId":"base:codex","recipientId":agent,
                             "projectId":pid,"skills":[ownSkill.url.path]]
    let skillTicket = try desk.submitTurn(skillOrder) as! Record
    let revisionA = try String(contentsOf:ownSkill.url,encoding:.utf8)
    try (revisionA + "\n版本 B").write(to:ownSkill.url,atomically:true,encoding:.utf8)
    try check(refused { try desk.resolveConsent(["id":skillTicket.string("approvalId"),"allow":true]) },"等待确认时更改技能正文需重新确认")
    let revisedTicket = try desk.submitTurn(skillOrder) as! Record
    try check((revisedTicket["skills"] as? [String]) == [ownSkill.name],"确认单展示已选技能")
    let approvedThread = try desk.resolveConsent(["id":revisedTicket.string("approvalId"),"allow":true]) as! String
    _ = try wait(approvedThread)
    try check(try lastCall().string("prompt").contains("版本 B"),"重新确认后的技能正文")
    let skillThread = try desk.send(["projectId":pid,"text":"读取说明","harnessId":"codex","skills":[ownSkill.url.path]])
    _ = try wait(skillThread)
    try (revisionA + "\n版本 C").write(to:ownSkill.url,atomically:true,encoding:.utf8)
    try desk.send(["threadId":skillThread,"text":"继续","skills":[ownSkill.url.path]]); _ = try wait(skillThread)
    let freshSkill = try lastCall()
    try check(!(freshSkill["args"] as! [String]).contains("resume") && freshSkill.string("prompt").contains("版本 C"),"同路径的新正文隔离原生会话")
    let denied = try ticket()
    _ = try desk.resolveConsent(["id":denied,"allow":false])
    try check(try desk.db.rows("SELECT id FROM messages WHERE threadId=?",[primary]).count == before,"拒绝不启动")
    try check(refused { try desk.resolveConsent(["id":denied,"allow":true]) },"确认一次有效")
    let changedTicket = try ticket()
    specialist["id"] = agent; specialist["boundary"] = "只处理测试"; _ = try desk.saveAgent(specialist)
    try check(refused { try desk.resolveConsent(["id":changedTicket,"allow":true]) },"修改岗位后旧确认失效")
    try check(refused { try desk.send(order) },"不能跳过审批")
    _ = try desk.resolveConsent(["id":try ticket(),"allow":true])
    let assigned = try wait(primary), assignedCall = try lastCall(), args = assignedCall["args"] as! [String]
    try check(assigned.string("agentId") == agent && args.contains("Read") && !args.contains("--resume") &&
        args.contains(where: { $0.contains("只处理测试") }),"角色、工具和独立的原生会话")
    specialist["name"] = "新岗位"; _ = try desk.saveAgent(specialist)
    let history = try (desk.thread(primary)["messages"] as! [Record]).last!
    try check(history.string("agentName") == "后端开发" && !history.string("agentSnapshot").contains("新岗位"),"不可变历史")
    try desk.send(["threadId":primary,"text":"back to default"])
    try check(try wait(primary).string("agentId") == "base:codex","普通消息回默认")
    try desk.toggleAgent(["id":agent,"enabled":false])
    try check(refused { try desk.submitTurn(order) },"不能派单给停用 Agent")
    // Two people may have the same display name, role text, CLI, tool set and approval mode.
    var peer: Record = ["name":"同名岗位","remit":"核对项目","boundary":"只读","harnessId":"claude",
                        "permission":"read","tools":["Read"],"approval":"direct"]
    let alpha = try desk.saveAgent(peer), beta = try desk.saveAgent(peer)
    let solo = try desk.send(["text":"命名岗位独立对话","defaultAgentId":alpha])
    try check(try wait(solo).string("agentId") == alpha && desk.thread(solo).string("projectId").isEmpty,"独立对话命名默认")
    try desk.send(["threadId":solo,"text":"继续同一岗位"]); _ = try wait(solo)
    try check((try lastCall()["args"] as! [String]).contains("--resume"),"相同岗位可原生续聊")
    try desk.send(["threadId":solo,"text":"另一岗位接手","recipientId":beta])
    try check(try wait(solo).string("agentId") == beta && !(try lastCall()["args"] as! [String]).contains("--resume"),"同名同协议执行人隔离")
    try desk.send(["threadId":solo,"text":"回到原岗位"])
    try check(try wait(solo).string("agentId") == alpha && !(try lastCall()["args"] as! [String]).contains("--resume"),"回归命名默认也不复用其他人的会话")
    peer["id"] = alpha; peer["tools"] = ["Grep"]; _ = try desk.saveAgent(peer)
    try desk.send(["threadId":solo,"text":"工具变更"]); _ = try wait(solo)
    let newTools = try lastCall()["args"] as! [String]
    try check(!newTools.contains("--resume") && newTools.contains("Grep") && !newTools.contains("Read"),"同 ID 的工具变动隔离")
    let extra = base.appendingPathComponent("共用文档"), alias = base.appendingPathComponent("文档别名")
    try manager.createDirectory(at:extra,withIntermediateDirectories:true)
    try manager.createSymbolicLink(at:alias,withDestinationURL:extra)
    let extraPath = extra.resolvingSymlinksInPath().path, original = project.resolvingSymlinksInPath().path
    try check(refused { try desk.attachFolders([extra,base.appendingPathComponent("missing")],to:pid) },"无效目录整批回滚")
    try check(try desk.projectPaths(pid) == [original],"原有单目录项目")
    try check(try desk.addProject([project,extra,alias]) == pid && desk.projectPaths(pid) == [original,extraPath],"多选、重复和别名去重")
    let scopedID = try desk.send(["text":"scope check","projectId":pid,"harnessId":"codex","permission":"edit"])
    _ = try wait(scopedID)
    let scopedCall = try lastCall()
    try check((scopedCall["args"] as! [String]).contains(extraPath) && scopedCall.string("prompt").contains("共用文档"),"将附加目录传入原生进程")
    try desk.toggleAgent(["id":agent,"enabled":true])
    let scopedTicket = try desk.submitTurn(["threadId":scopedID,"recipientId":agent,"text":"检查范围"]) as! Record
    try check(scopedTicket["folders"] as? [String] == [original,extraPath],"审批展示完整目录范围")
    try desk.changeProjectFolder(["id":pid,"path":extraPath],makePrimary:true)
    try check(refused { try desk.resolveConsent(["id":scopedTicket.string("approvalId"),"allow":true]) },"改变目录后旧审批失效")
    try desk.send(["threadId":scopedID,"text":"continue","permission":"edit"]); _ = try wait(scopedID)
    let moved = try lastCall()
    try check(sameDirectory(moved.string("cwd"),extra) && !(moved["args"] as! [String]).contains("resume"),"新主目录、新进程和旧线程")
    try check(try !desk.skills(project:pid).contains { $0.url.path == ownSkill.url.path },"仅发现主目录技能")
    try desk.changeProjectFolder(["id":pid,"path":original],makePrimary:false)
    try check(refused { try desk.changeProjectFolder(["id":pid,"path":extraPath],makePrimary:false) } && manager.fileExists(atPath:original),"主目录受保护、移出保留文件")
    try check(try desk.projectPaths(pid) == [extraPath],"移出后目录清单")
    print("PASS  多文件夹去重、原生传参、权限、换主目录、旧审批及对话连续性")
    let small = TurnMemories([["body":"猫猫猫"],["body":"1234"],["body":"好"]],limit:4)
    try check(small.entries.map { $0.string("body") } == ["猫猫猫","好"] && small.skipped == 1,"按完整条目计算 Unicode 正文预算")
    _ = try desk.saveMemory(["scope":"personal","body":"PERSONAL_PREF"])
    let savedProject = try desk.saveMemory(["scope":"project","ownerId":pid,"body":"PROJECT_RULE"])
    _ = try desk.saveMemory(["scope":"thread","ownerId":scopedID,"body":"THREAD_NOTE"])
    _ = try desk.saveMemory(["scope":"thread","ownerId":solo,"body":"OTHER_PRIVATE"])
    try check(refused { try desk.saveMemory(["scope":"project","ownerId":"missing","body":"test"]) } &&
              refused { try desk.saveMemory(["scope":"personal","body":String(repeating:"字",count:1201)]) },"记忆范围与长度校验")
    let preview = try desk.previewMemories(["threadId":scopedID,"projectId":"ignored"])
    try check((preview["entries"] as! [Record]).map { $0.string("body") } == ["THREAD_NOTE","PROJECT_RULE","PERSONAL_PREF"],"预览按真实会话归属选取和排序")
    let other = try desk.previewMemories(["threadId":solo,"projectId":pid])
    try check((other["entries"] as! [Record]).map { $0.string("body") } == ["OTHER_PRIVATE","PERSONAL_PREF"],"独立对话隔离项目记忆")
    try desk.send(["threadId":scopedID,"text":"with notes"]); _ = try wait(scopedID)
    let withNotes = try lastCall().string("prompt")
    try check(["PERSONAL_PREF","PROJECT_RULE","THREAD_NOTE"].allSatisfy { withNotes.contains($0) } &&
        !withNotes.contains("OTHER_PRIVATE"),"实际输入与预览一致")
    let noteTicket = try desk.submitTurn(["threadId":scopedID,"recipientId":agent,"text":"apply"]) as! Record
    try check((noteTicket["memories"] as! [Record]).count == 3,"审批可检查本轮记忆")
    try desk.saveMemory(["id":savedProject,"scope":"project","ownerId":pid,"body":"REVISED_RULE"])
    try check(refused { try desk.resolveConsent(["id":noteTicket.string("approvalId"),"allow":true]) },"编辑记忆会撤销旧审批")
    try desk.send(["threadId":scopedID,"text":"disable this time","useMemory":false]); _ = try wait(scopedID)
    let without = try lastCall()
    try check(!without.string("prompt").contains("THREAD_NOTE") && !(without["args"] as! [String]).contains("resume"),"本轮关闭会重新启动原生会话")
    try desk.send(["threadId":scopedID,"text":"next turn"]); _ = try wait(scopedID)
    let restored = try lastCall()
    try check(restored.string("prompt").contains("REVISED_RULE") && !restored.string("prompt").contains("PROJECT_RULE") &&
        !(restored["args"] as! [String]).contains("resume"),"下轮恢复、只注入新条目")
    try desk.send(["threadId":scopedID,"text":"unchanged"]); _ = try wait(scopedID)
    try check((try lastCall()["args"] as! [String]).contains("resume"),"同范围同记忆可续聊")
    try check(try !desk.db.first("SELECT sessionKey FROM threads WHERE id=?",[scopedID]).string("sessionKey").contains("REVISED_RULE"),"恢复键只保存记忆摘要")
    print("PASS  unit · 记忆预算与优先级；integration · 实际输入、跨项目隔离、编辑、审批、逐轮关闭与原生续聊")
    let bad = try desk.send(["text": "FAIL_THIS_TURN", "harnessId": "codex", "permission": "read"])
    try check(try wait(bad).string("error") == "fixture failure", "执行失败详情")
    let partialFailure = try desk.send(["text":"PARTIAL_THEN_FAILED","harnessId":"codex","permission":"read"])
    let partialRow = try wait(partialFailure)
    try check(partialRow.string("status") == "failed" && !partialRow.string("error").isEmpty &&
        partialRow.string("body") == "部分响应" && desk.db.first("SELECT sessionId FROM threads WHERE id=?",[partialFailure]).string("sessionId").isEmpty,
        "保留部分输出，零退出码不覆盖明确失败终态")
    let stop = try desk.send(["text": "WAIT_FOR_STOP", "harnessId": "stdio", "permission": "own"])
    try until { ((try desk.thread(stop)["messages"] as! [Record]).last?.string("body") ?? "").contains("working") }
    desk.stop(stop)
    try check(try wait(stop).string("status") == "stopped", "取消运行")
    try desk.db.execute("UPDATE messages SET status='running' WHERE id=(SELECT max(id) FROM messages)")
}

signal(SIGPIPE, SIG_IGN)
let base = FileManager.default.temporaryDirectory.appendingPathComponent("relay-core-" + identifier())
do {
    defer { try? FileManager.default.removeItem(at: base) }
    let resources = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
    let retryRoot = base.appendingPathComponent("retry")
    let blockedFile = retryRoot.appendingPathComponent("workspace.sqlite3")
    try FileManager.default.createDirectory(at:blockedFile,withIntermediateDirectories:true)
    try check((try? Workspace(root:retryRoot,resources:resources,home:base)) == nil,"数据库无法打开时报告错误")
    try FileManager.default.removeItem(at:blockedFile)
    let retry = try Workspace(root:retryRoot,resources:resources,home:base)
    try withExtendedLifetime(retry) {
        try check((try? Workspace(root:retryRoot,resources:resources,home:base)) == nil,"正在使用的工作区继续保持独占")
    }
    try exercise(base, resources: resources)
    let restarted = try Workspace(root: base.appendingPathComponent("data"), resources: resources, home: base)
    try check(try restarted.search("NeedleToken").count > 0, "重启后可搜索历史消息")
    try check(try restarted.db.rows("SELECT id FROM messages WHERE status='running'").isEmpty, "异常退出恢复")
    try check(try restarted.memories().contains { $0.string("body") == "REVISED_RULE" },"本地记忆重启恢复")
    print("PASS  会话、恢复、搜索、权限、Skills、插件、进程取消")
} catch {
    FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
    exit(1)
}
