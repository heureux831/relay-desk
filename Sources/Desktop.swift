import AppKit
import WebKit

final class DeskWindow: NSObject, WKScriptMessageHandlerWithReply, WKNavigationDelegate {
    let window: NSWindow
    let web: WKWebView
    let desk: Workspace
    let entry: URL
    private let pasteboard: NSPasteboard
    private let openExternal: (URL) -> Bool
    typealias FolderChooser = (NSOpenPanel, NSWindow, @escaping ([URL]) -> Void) -> Void
    private let chooseFolders: FolderChooser

    static func presentFolderPanel(_ picker: NSOpenPanel, _ window: NSWindow, _ selected: @escaping ([URL]) -> Void) {
        picker.beginSheetModal(for:window) { result in selected(result == .OK ? picker.urls : []) }
    }

    init(desk: Workspace, resources: URL, websiteData: WKWebsiteDataStore = .default(),
         pasteboard: NSPasteboard = .general, openExternal: @escaping (URL) -> Bool = { NSWorkspace.shared.open($0) },
         chooseFolders: @escaping FolderChooser = DeskWindow.presentFolderPanel) {
        self.chooseFolders = chooseFolders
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
        applyAppearance((try? desk.preferences()["appearance"]) ?? "system")
        window.backgroundColor = .windowBackgroundColor
        web.underPageBackgroundColor = .windowBackgroundColor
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

    private func applyAppearance(_ value: String) {
        switch value {
        case "dark": window.appearance = NSAppearance(named:.darkAqua)
        case "light": window.appearance = NSAppearance(named:.aqua)
        default: window.appearance = nil
        }
    }

    func event(_ kind: String, _ payload: Record = [:]) {
        web.callAsyncJavaScript("window.relayEvent?.(kind, payload)", arguments: ["kind": kind, "payload": kind == "progress" ? webRowID(payload,key:"id") : payload],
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
        if ["project.add", "project.attach", "plugin.import"].contains(action) {
            let picker = NSOpenPanel()
            picker.canChooseDirectories = true
            picker.canChooseFiles = false
            picker.allowsMultipleSelection = action != "plugin.import"
            picker.prompt = action == "plugin.import" ? "导入插件" : "选取文件夹"
            picker.message = action == "plugin.import" ? "选择包含 Skills 的本地插件目录" : "可多选文件夹，主目录可在项目中更改"
            chooseFolders(picker,window) { urls in
                guard let first = urls.first else { reply(NSNull(), nil); return }
                do {
                    if action == "project.add" { reply(try self.desk.addProject(urls), nil) }
                    else if action == "project.attach" { try self.desk.attachFolders(urls,to:input.string("id")); reply(true,nil) }
                    else { try self.desk.importPlugin(first); reply(true, nil) }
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
            } else {
                let result = try desk.perform(action, input:input)
                if action == "preference.set", input.string("key") == "appearance" { applyAppearance(input.string("value")) }
                reply(result,nil)
            }
        } catch { reply(nil, error.localizedDescription) }
    }
}

struct DesktopPaths {
    let resources: URL
    let data: URL

    init(bundle: URL?, support: URL, development: [String:String]? = nil) throws {
        let normalData = support.appendingPathComponent("Relay Desk",isDirectory:true)
        if let development {
            guard let root = development["RELAY_DESK_SOURCE_ROOT"], root.hasPrefix("/") else {
                throw DeskError("请从仓库目录使用 ./run.sh 启动。")
            }
            resources = URL(fileURLWithPath:root,isDirectory:true).appendingPathComponent("Resources",isDirectory:true)
            data = development["RELAY_DESK_DEV_DATA"].flatMap { $0.hasPrefix("/") ? URL(fileURLWithPath:$0,isDirectory:true) : nil } ?? normalData
        } else {
            guard let bundle else { throw DeskError("缺少应用资源。") }
            resources = bundle; data = normalData
        }
        guard FileManager.default.fileExists(atPath:resources.appendingPathComponent("ui/index.html").path) else {
            throw DeskError("找不到 Relay Desk 界面资源，请检查源码或应用目录。")
        }
    }
}

final class DeskDelegate: NSObject, NSApplicationDelegate {
    private var desktop: DeskWindow?
    private var timer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        do {
            let support = try FileManager.default.url(for:.applicationSupportDirectory,in:.userDomainMask,appropriateFor:nil,create:true)
            #if RELAY_SOURCE
            let paths = try DesktopPaths(bundle:nil,support:support,development:ProcessInfo.processInfo.environment)
            #else
            let paths = try DesktopPaths(bundle:Bundle.main.resourceURL,support:support)
            #endif
            let desk = try Workspace(root:paths.data,resources:paths.resources)
            desktop = DeskWindow(desk:desk,resources:paths.resources)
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
        route(appMenu, "设置…", ",", "settings")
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
