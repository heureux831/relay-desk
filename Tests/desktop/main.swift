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
    let desk = try Workspace(root: base.appendingPathComponent("state"), resources: resources, home: base)
    defer { desk.shutdown() }
    let folder = base.appendingPathComponent("测试项目", isDirectory: true)
    try files.createDirectory(at: folder, withIntermediateDirectories: true)
    let desktop = DeskWindow(desk: desk, resources: resources, websiteData: .nonPersistent())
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
            _ = try desk.addProject(folder)
            try "RELAY_READ_OK".write(to:folder.appendingPathComponent("allowed.txt"),atomically:true,encoding:.utf8)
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
    _ = try desk.addProject(folder)
    _ = try await desktop.web.callAsyncJavaScript("await window.relayEvent('state', {}); return true", arguments: [:], in: nil, contentWorld: .page)
    let script = try String(contentsOf: project.appendingPathComponent("Tests/desktop/flow.js"), encoding: .utf8)
    let result = try await desktop.web.callAsyncJavaScript(script, arguments: [:], in: nil, contentWorld: .page)
    print(result as? String ?? "PASS")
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
