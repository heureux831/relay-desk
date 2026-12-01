import AppKit
import WebKit

final class DeskWindow: NSObject, WKScriptMessageHandlerWithReply, WKNavigationDelegate {
    let window: NSWindow
    let web: WKWebView
    let desk: Workspace
    let entry: URL
    private let pasteboard: NSPasteboard
    private let openExternal: (URL) -> Bool

    init(desk: Workspace, resources: URL, websiteData: WKWebsiteDataStore = .default(),
         pasteboard: NSPasteboard = .general, openExternal: @escaping (URL) -> Bool = { NSWorkspace.shared.open($0) }) {
        self.pasteboard = pasteboard
        self.openExternal = openExternal
        self.desk = desk
        entry = resources.appendingPathComponent("ui/index.html")
        let config = WKWebViewConfiguration()
        config.websiteDataStore = websiteData
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        web = WKWebView(frame: .zero, configuration: config)
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1190, height: 790),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                          backing: .buffered, defer: false)
        super.init()
        window.title = "Relay Desk"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 745, height: 530)
        window.appearance = NSAppearance(named: .aqua)
        window.backgroundColor = NSColor(calibratedWhite: 0.977, alpha: 1)
        window.contentView = web
        window.center()
        window.setFrameAutosaveName("RelayDesk.Main")
        web.navigationDelegate = self
        config.userContentController.addScriptMessageHandler(self, contentWorld: .page, name: "desk")
        desk.notify = { [weak self] kind, payload in self?.event(kind, payload) }
        web.loadFileURL(entry, allowingReadAccessTo: entry.deletingLastPathComponent())
    }

    func show() {
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func event(_ kind: String, _ payload: Record = [:]) {
        web.callAsyncJavaScript("window.relayEvent?.(kind, payload)", arguments: ["kind": kind, "payload": payload],
                                in: nil, in: .page, completionHandler: nil)
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        decisionHandler(action.targetFrame?.isMainFrame == true && action.request.url?.standardizedFileURL == entry.standardizedFileURL ? .allow : .cancel)
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage,
                               replyHandler reply: @escaping (Any?, String?) -> Void) {
        guard message.frameInfo.isMainFrame, message.frameInfo.request.url?.standardizedFileURL == entry.standardizedFileURL,
              let request = message.body as? Record else {
            reply(nil, "无效的窗口请求。")
            return
        }
        let action = request.string("action")
        let input = request["input"] as? Record ?? [:]
        if ["project.add", "plugin.import"].contains(action) {
            let picker = NSOpenPanel()
            picker.canChooseDirectories = true
            picker.canChooseFiles = false
            picker.allowsMultipleSelection = false
            picker.prompt = action == "project.add" ? "添加项目" : "导入插件"
            picker.message = action == "project.add" ? "选择此项目的工作目录" : "选择包含 Skills 的本地插件目录"
            picker.beginSheetModal(for: window) { result in
                guard result == .OK, let url = picker.url else { reply(NSNull(), nil); return }
                do {
                    if action == "project.add" { reply(try self.desk.addProject(url), nil) }
                    else { try self.desk.importPlugin(url); reply(true, nil) }
                } catch { reply(nil, error.localizedDescription) }
            }
            return
        }
        do {
            if action == "copy" {
                pasteboard.clearContents()
                reply(pasteboard.setString(input.string("text"), forType: .string), nil)
            } else if action == "link.open" {
                guard let url = URL(string: input.string("url")), ["http", "https"].contains(url.scheme?.lowercased() ?? ""),
                      url.host != nil else { throw DeskError("链接地址无效。") }
                reply(openExternal(url), nil)
            } else { reply(try desk.perform(action, input: input), nil) }
        } catch { reply(nil, error.localizedDescription) }
    }
}

final class DeskDelegate: NSObject, NSApplicationDelegate {
    private var desktop: DeskWindow?
    private var timer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        do {
            let data = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                   appropriateFor: nil, create: true).appendingPathComponent("Relay Desk")
            guard let resources = Bundle.main.resourceURL else { throw DeskError("缺少应用资源。") }
            let desk = try Workspace(root: data, resources: resources)
            desktop = DeskWindow(desk: desk, resources: resources)
            setupMenus()
            desktop?.show()
            desk.tick()
            timer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak desk] _ in desk?.tick() }
        } catch {
            let alert = NSAlert()
            alert.messageText = "Relay Desk 无法启动"
            alert.informativeText = error.localizedDescription
            alert.runModal()
            NSApp.terminate(nil)
        }
    }

    private func setupMenus() {
        let bar = NSMenu()
        func menu(_ title: String) -> NSMenu {
            let item = NSMenuItem()
            bar.addItem(item)
            let sub = NSMenu(title: title)
            bar.setSubmenu(sub, for: item)
            return sub
        }
        func route(_ menu: NSMenu, _ title: String, _ key: String, _ command: String) {
            let item = menu.addItem(withTitle: title, action: #selector(menuAction(_:)), keyEquivalent: key)
            item.representedObject = command
            item.target = self
        }
        let appMenu = menu("Relay Desk")
        appMenu.addItem(withTitle: "关于 Relay Desk", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        route(appMenu, "Harness 设置…", ",", "settings")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "隐藏 Relay Desk", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(withTitle: "退出 Relay Desk", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let file = menu("文件")
        route(file, "新建独立对话", "n", "new")
        route(file, "打开项目文件夹…", "o", "project")
        route(file, "搜索对话…", "k", "search")
        file.addItem(withTitle: "关闭窗口", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        let edit = menu("编辑")
        for (label, action, key) in [("撤销", "undo:", "z"), ("重做", "redo:", "Z"), ("剪切", "cut:", "x"),
                                     ("复制", "copy:", "c"), ("粘贴", "paste:", "v"), ("全选", "selectAll:", "a")] {
            edit.addItem(withTitle: label, action: NSSelectorFromString(action), keyEquivalent: key)
        }
        let window = menu("窗口")
        window.addItem(withTitle: "最小化", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        window.addItem(withTitle: "缩放", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        NSApp.windowsMenu = window
        NSApp.mainMenu = bar
    }

    @objc private func menuAction(_ sender: NSMenuItem) {
        if let command = sender.representedObject as? String { desktop?.event("command", ["name": command]) }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationWillTerminate(_ notification: Notification) {
        timer?.invalidate()
        desktop?.desk.shutdown()
    }
}
