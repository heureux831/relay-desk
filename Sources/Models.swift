import Foundation

func modelID(_ value: Any) throws -> String {
    guard let raw = value as? String, raw.rangeOfCharacter(from: .controlCharacters) == nil else {
        throw DeskError("模型 ID 需要是单行文本。")
    }
    let id = raw.trimmingCharacters(in: .whitespaces)
    guard !id.hasPrefix("-") else { throw DeskError("模型 ID 不能以短横线开头。") }
    return id
}

extension Dictionary where Key == String, Value == Any {
    func threadModels() throws -> [String: String] {
        if let models = self["modelOverrides"] as? [String: String] { return models }
        guard let json = self["modelOverrides"] as? String else { return [:] }
        return try JSONDecoder().decode([String: String].self, from: Data(json.utf8))
    }
}

private struct SavedModel: Decodable { let model: String }

private struct CodexCatalog: Decodable {
    struct Entry: Decodable {
        let slug: String
        let display_name: String?
        let visibility: String?
    }
    let models: [Entry]

    static func load(home: URL) -> Self? {
        let directory = ProcessInfo.processInfo.environment["CODEX_HOME"].flatMap { $0.nonempty }.map { URL(fileURLWithPath: $0) }
            ?? home.appendingPathComponent(".codex")
        let url = directory.appendingPathComponent("models_cache.json")
        guard let info = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
              info.isRegularFile == true, let size = info.fileSize, size <= 8 * 1024 * 1024,
              let bytes = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Self.self, from: bytes)
    }
}

extension Workspace {
    func modelOptions(_ profileID: String) throws -> [[String: String]] {
        let profile = try db.first("SELECT * FROM harnesses WHERE id=?", [profileID])
        let adapter = try Adapter(profile: profile)
        guard adapter != .stdio else { return [] }
        var options: [[String: String]] = []
        var seen = Set<String>()
        func add(_ raw: String, name: String = "", source: String) {
            guard let id = try? modelID(raw), !id.isEmpty, seen.insert(id).inserted else { return }
            options.append(["id": id, "name": name.nonempty ?? id, "source": source])
        }
        add(profile.string("model"), source: "工具配置")
        let recent = try db.rows("""
            SELECT agentSnapshot FROM messages WHERE harnessId=? AND role='assistant' AND status='done'
            ORDER BY id DESC LIMIT 40
            """, [profileID])
        for row in recent {
            if let run = try? JSONDecoder().decode(SavedModel.self, from: Data(row.string("agentSnapshot").utf8)) {
                add(run.model, source: "最近使用")
            }
        }
        if adapter == .codex, let codex = CodexCatalog.load(home: catalog.home) {
            for entry in codex.models where entry.visibility == "list" {
                add(entry.slug, name: entry.display_name ?? "", source: "Codex 本机目录")
            }
            return options
        }
        let suggestions: [String]
        switch adapter {
        case .codex: suggestions = ["gpt-5.5", "gpt-5.4", "gpt-5.3-codex"]
        case .claude: suggestions = ["sonnet", "opus", "haiku", "claude-haiku-4-5-20251001"]
        case .gemini: suggestions = ["auto", "pro", "flash", "flash-lite"]
        case .opencode: suggestions = ["openai/gpt-5.4", "anthropic/claude-sonnet-4-6"]
        case .copilot: suggestions = ["auto", "gpt-5.4", "claude-sonnet-4.6"]
        case .cursor: suggestions = ["auto", "gpt-5", "sonnet-4-thinking"]
        case .stdio: return []
        }
        for id in suggestions { add(id, source: "常用模型") }
        return options
    }
}
