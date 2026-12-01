import AppKit
import WebKit

@MainActor
func runSmoke() async throws {
    let files = FileManager.default
    let project = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
    let resources = project.appendingPathComponent("build/Relay Desk.app/Contents/Resources", isDirectory: true)
    let base = files.temporaryDirectory.appendingPathComponent("relay-window-" + identifier())
    defer { try? files.removeItem(at: base) }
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
