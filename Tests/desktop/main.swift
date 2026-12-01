import AppKit
import WebKit

@MainActor
func runSmoke() async throws {
    let files = FileManager.default
    let project = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
    let resources = project.appendingPathComponent("Resources", isDirectory: true)
    let phase = CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : "smoke"
    let ephemeral = phase == "smoke"
    let base = ephemeral ? files.temporaryDirectory.appendingPathComponent("relay-window-" + identifier()) :
        URL(fileURLWithPath: CommandLine.arguments[3],isDirectory:true)
    defer { if ephemeral { try? files.removeItem(at: base) } }
    let expectedData = base.appendingPathComponent("isolated",isDirectory:true)
    let source = try DesktopPaths(bundle:nil,support:base,development:["RELAY_DESK_SOURCE_ROOT":project.path,"RELAY_DESK_DEV_DATA":expectedData.path])
    let installed = try DesktopPaths(bundle:resources,support:base)
    guard source.resources.path == resources.path, source.data.path == expectedData.path,
          installed.data.lastPathComponent == "Relay Desk", (try? DesktopPaths(bundle:nil,support:base)) == nil else {
        throw DeskError("源码和安装版启动路径错误")
    }
    let desk = try Workspace(root: base.appendingPathComponent("state"), resources: resources, home: base)
    defer { desk.shutdown() }
    let folder = base.appendingPathComponent("测试项目", isDirectory: true)
    try files.createDirectory(at: folder, withIntermediateDirectories: true)
    let extra = base.appendingPathComponent("附加资料",isDirectory:true)
    try files.createDirectory(at:extra,withIntermediateDirectories:true)
    let pasteboard = NSPasteboard.withUniqueName()
    defer { pasteboard.releaseGlobally() }
    var openedURL: URL?
    var folderSelections: [[URL]] = []
    let desktop = DeskWindow(desk: desk, resources: resources, websiteData: .nonPersistent(),pasteboard:pasteboard,
                             openExternal:{ openedURL = $0; return true },chooseFolders:{ picker,window,selected in
        if folderSelections.isEmpty { DeskWindow.presentFolderPanel(picker,window,selected) }
        else { selected(folderSelections.removeFirst()) }
    })
    desktop.window.orderBack(nil)
    let deadline = Date().addingTimeInterval(15)
    while Date() < deadline {
        if (try? await desktop.web.evaluateJavaScript("!!document.querySelector('#prompt')")) as? Bool == true { break }
        try await Task.sleep(nanoseconds: 100_000_000)
    }
    guard (try? await desktop.web.evaluateJavaScript("!!document.querySelector('#prompt')")) as? Bool == true else {
        let body = try? await desktop.web.evaluateJavaScript("document.body?.innerText")
        throw DeskError("窗口未完成初始化 \(String(describing: body))")
    }
    if !ephemeral {
        if phase == "workbench" {
            let live = CommandLine.arguments.contains("--live")
            let fake = base.appendingPathComponent("fixture-cli")
            if !live {
                try files.copyItem(at:project.appendingPathComponent("Tests/desktop/cli_fixture.py"),to:fake)
                try files.setAttributes([.posixPermissions:0o700],ofItemAtPath:fake.path)
            }
            for (kind, model) in [("codex","gpt-5"),("claude","sonnet")] {
                try desk.saveHarness(["id":kind,"name":kind == "codex" ? "Codex" : "Claude Code","adapter":kind,
                                      "executable":live ? kind : fake.path,"model":model])
            }
            _ = try desk.addProject([folder,extra])
            try "RELAY_READ_OK".write(to:extra.appendingPathComponent("allowed.txt"),atomically:true,encoding:.utf8)
            try "ORIGINAL".write(to:folder.appendingPathComponent("protected.txt"),atomically:true,encoding:.utf8)
        }
        _ = try await desktop.web.callAsyncJavaScript("await window.relayEvent('state', {}); return true",arguments:[:],in:nil,contentWorld:.page)
        let script = try String(contentsOf:project.appendingPathComponent("Tests/desktop/workbench.js"),encoding:.utf8)
        let result = try await desktop.web.callAsyncJavaScript(script,arguments:["phase":phase],in:nil,contentWorld:.page)
        guard try String(contentsOf:folder.appendingPathComponent("protected.txt"),encoding:.utf8) == "ORIGINAL" else {
            throw DeskError("禁止的 Write 改变了测试文件")
        }
        print(result as? String ?? "PASS")
        return
    }
    let snapshot = try await desktop.web.takeSnapshot(configuration: nil)
    if let tiff = snapshot.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff) {
        try bitmap.representation(using: .png, properties: [:])?.write(to: project.appendingPathComponent("build/welcome.png"))
    }
    try desk.db.execute("UPDATE harnesses SET executable=?",[base.appendingPathComponent("unconfigured-cli").path])
    let reference = base.appendingPathComponent("接口契约",isDirectory:true)
    try files.createDirectory(at:reference,withIntermediateDirectories:true)
    folderSelections = [[folder,extra],[reference]]
    _ = try await desktop.web.callAsyncJavaScript("return await window.webkit.messageHandlers.desk.postMessage({action:'project.add',input:{}})",arguments:[:],in:nil,contentWorld:.page)
    _ = try await desktop.web.callAsyncJavaScript("await window.relayEvent('state', {}); return true", arguments: [:], in: nil, contentWorld: .page)
    let script = try String(contentsOf: project.appendingPathComponent("Tests/desktop/flow.js"), encoding: .utf8)
    let result = try await desktop.web.callAsyncJavaScript(script, arguments: [:], in: nil, contentWorld: .page)
    print(result as? String ?? "PASS")
    let preferencesTest = try String(contentsOf:project.appendingPathComponent("Tests/desktop/preferences.js"),encoding:.utf8)
    let preferencesResult = try await desktop.web.callAsyncJavaScript(preferencesTest,arguments:[:],in:nil,contentWorld:.page)
    print(preferencesResult as? String ?? "PASS")
    guard desktop.window.appearance == nil else { throw DeskError("跟随系统时窗口仍固定为一种外观") }
    let originalAppearance = NSApp.appearance
    for (name,dark) in [(NSAppearance.Name.darkAqua,true),(.aqua,false)] {
        NSApp.appearance = NSAppearance(named:name)
        let followed = try await desktop.web.callAsyncJavaScript("""
            for (let i=0;i<120;i++) {
                if (matchMedia("(prefers-color-scheme: dark)").matches === dark) return true;
                await new Promise(resolve=>setTimeout(resolve,25));
            }
            return false;
            """,arguments:["dark":dark],in:nil,contentWorld:.page)
        guard followed as? Bool == true else { throw DeskError("系统外观变化未反映在窗口中") }
    }
    NSApp.appearance = originalAppearance
    let sidebarTest = try String(contentsOf:project.appendingPathComponent("Tests/desktop/sidebar.js"),encoding:.utf8)
    let sidebarResult = try await desktop.web.callAsyncJavaScript(sidebarTest,arguments:[:],in:nil,contentWorld:.page)
    print(sidebarResult as? String ?? "PASS")
    let slow = base.appendingPathComponent("slow-cli")
    try "#!/bin/sh\ncat >/dev/null\necho STOP_TEST_STARTED\nexec /bin/sleep 30\n".write(to:slow,atomically:true,encoding:.utf8)
    try files.setAttributes([.posixPermissions:0o700],ofItemAtPath:slow.path)
    try desk.saveHarness(["id":"slow","name":"停止测试","adapter":"stdio","executable":slow.path])
    try desk.saveHarness(["id":"archived","name":"历史工具配置","adapter":"stdio","executable":"/bin/cat"])
    try desk.db.execute("UPDATE harnesses SET adapter='retired' WHERE id='archived'")
    let oldThread = try desk.db.first("SELECT id FROM threads ORDER BY rowid LIMIT 1").string("id")
    let oldRun: Int64 = 9_007_199_254_740_993
    for (id,body,config) in [(oldRun-1,"第一条历史消息","{}"),(oldRun,"第二条历史消息","{")] {
        try desk.db.execute("INSERT INTO messages(id,threadId,role,body,status,harness,permission,skills,created,agentSnapshot) VALUES(?,?,'assistant',?,'done','历史工具','read','[]',0,?)",[id,oldThread,body,config])
        try desk.db.execute("INSERT INTO runs(messageId,started) VALUES(?,0)",[id])
    }
    let review = try String(contentsOf:project.appendingPathComponent("Tests/desktop/review.js"),encoding:.utf8)
    desktop.window.setContentSize(NSSize(width:745,height:530))
    let audited = try await desktop.web.callAsyncJavaScript(review,arguments:["oldRun":String(oldRun)],in:nil,contentWorld:.page)
    print(audited as? String ?? "PASS")
    guard openedURL?.absoluteString == "https://example.invalid/relay-audit",
          pasteboard.string(forType:.string)?.contains("测试链接") == true else { throw DeskError("复制或链接未到达原生桥") }
    for (page, action) in [("new","project-add"),("new","folder-attach"),("plugins","plugin-import")] {
        _ = try await desktop.web.callAsyncJavaScript("""
            await window.relayEvent("command",{name:page});
            if (action === "folder-attach") document.querySelector('[data-act="project-folders"]').click();
            document.querySelector('[data-act="'+action+'"]').click(); return true
            """,arguments:["page":page,"action":action],in:nil,contentWorld:.page)
        let deadline = Date().addingTimeInterval(8)
        while desktop.window.attachedSheet == nil && Date() < deadline { try await Task.sleep(nanoseconds:30_000_000) }
        guard let sheet = desktop.window.attachedSheet else { throw DeskError("文件夹选择器未出现 \(action)") }
        guard (sheet as? NSOpenPanel)?.allowsMultipleSelection == (action != "plugin-import") else { throw DeskError("目录多选设置错误") }
        desktop.window.endSheet(sheet,returnCode:.cancel)
        while desktop.window.attachedSheet != nil && Date() < deadline { try await Task.sleep(nanoseconds:30_000_000) }
        guard desktop.window.attachedSheet == nil else { throw DeskError("无法取消目录选择") }
    }
    print("PASS  真实目录选择器取消、隔离剪贴板和外链分发")
    desktop.window.orderOut(nil)
}

signal(SIGPIPE, SIG_IGN)
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
Task { @MainActor in
    do { try await runSmoke(); exit(0) }
    catch {
        let issue = error as NSError
        FileHandle.standardError.write(Data(("\(issue.localizedDescription) \(issue.userInfo)\n").utf8))
        exit(1)
    }
}
app.run()
