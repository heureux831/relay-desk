import Foundation

struct Skill {
    let url: URL
    let name: String
    let detail: String
    let source: String
    var record: Record { ["id": url.path, "name": name, "detail": detail, "source": source] }

    func instructions() throws -> String {
        guard (try url.resourceValues(forKeys:[.isRegularFileKey])).isRegularFile == true else {
            throw DeskError("找不到技能文件 \(name)。")
        }
        let file = try FileHandle(forReadingFrom:url)
        defer { try? file.close() }
        let limit = 131_072
        var bytes = Data()
        while bytes.count <= limit, let chunk = try file.read(upToCount:limit + 1 - bytes.count), !chunk.isEmpty {
            bytes.append(chunk)
        }
        guard bytes.count <= limit else { throw DeskError("Skill \(name) 超过 128 KiB，无法附加到本次请求。") }
        guard let body = String(data:bytes,encoding:.utf8) else { throw DeskError("Skill \(name) 需要 UTF-8 编码。") }
        return "Skill: \(name)\nDirectory: \(url.deletingLastPathComponent().path)\n\(body)"
    }
}

struct AttachedSkill {
    let name: String
    let instructions: String
    let digest: String

    init(_ skill: Skill) throws {
        name = skill.name
        instructions = try skill.instructions()
        digest = contentDigest(instructions)
    }
}

struct SkillCatalog {
    let home: URL
    private let files = FileManager.default

    func inFolder(_ folder: URL, source: String) -> [Skill] {
        let children = (try? files.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
        let directories = [folder] + children.sorted { $0.lastPathComponent < $1.lastPathComponent }
        return directories.compactMap { directory in
            let url = directory.appendingPathComponent("SKILL.md")
            guard (try? url.resourceValues(forKeys:[.isRegularFileKey]).isRegularFile) == true,
                  let file = try? FileHandle(forReadingFrom: url) else { return nil }
            defer { try? file.close() }
            let head = String(decoding: (try? file.read(upToCount: 8192)) ?? Data(), as: UTF8.self)
            let lines = head.components(separatedBy: .newlines)
            var name = directory.lastPathComponent
            var detail = ""
            if lines.first?.trimmingCharacters(in: .whitespaces) == "---" {
                let fields = Array(lines.dropFirst().prefix { $0.trimmingCharacters(in: .whitespaces) != "---" })
                for (index, field) in fields.enumerated() {
                    if field.hasPrefix("name:") { name = clean(String(field.dropFirst(5))) }
                    if field.hasPrefix("description:") {
                        detail = clean(String(field.dropFirst(12)))
                        if [">", "|", ">-", "|-", ""].contains(detail) {
                            detail = fields.dropFirst(index + 1).prefix { $0.hasPrefix(" ") || $0.hasPrefix("\t") }
                                .map(clean).joined(separator: " ")
                        }
                    }
                }
            }
            return Skill(url: url.resolvingSymlinksInPath(), name: name.isEmpty ? directory.lastPathComponent : name,
                         detail: String(detail.prefix(280)), source: source)
        }
    }

    private func clean(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
    }

    func pluginSkills(at root: URL, name: String) -> [Skill] {
        let nested = root.appendingPathComponent("skills")
        return inFolder(files.fileExists(atPath: nested.path) ? nested : root, source: name)
    }

    func discover(project: URL?, plugins: [Record]) -> [Skill] {
        var skills: [Skill] = []
        if let project {
            for directory in [".agents/skills", ".claude/skills", ".codex/skills", ".gemini/skills", ".opencode/skills", ".github/skills", ".cursor/skills"] {
                skills += inFolder(project.appendingPathComponent(directory), source: "项目")
            }
        }
        for plugin in plugins where plugin.flag("enabled") {
            skills += pluginSkills(at: URL(fileURLWithPath: plugin.string("path")), name: plugin.string("name"))
        }
        for (directory, source) in [(".agents/skills", "个人"), (".codex/skills", "Codex"), (".claude/skills", "Claude Code"),
                                    (".gemini/skills", "Gemini CLI"), (".config/opencode/skills", "OpenCode"),
                                    (".copilot/skills", "Copilot"), (".cursor/skills", "Cursor")] {
            skills += inFolder(home.appendingPathComponent(directory), source: source)
        }
        var seen = Set<String>()
        return skills.filter { seen.insert($0.url.path).inserted }
    }

    func pluginInfo(at url: URL) throws -> (String, String) {
        var name = url.lastPathComponent
        var detail = ""
        for path in [".codex-plugin/plugin.json", ".claude-plugin/plugin.json", "plugin.json"] {
            let manifest = url.appendingPathComponent(path)
            guard files.fileExists(atPath: manifest.path) else { continue }
            guard let data = try? Data(contentsOf: manifest),
                  let info = try? JSONSerialization.jsonObject(with: data) as? Record else {
                throw DeskError("无法读取插件清单 \(path)。")
            }
            if !info.string("name").isEmpty { name = info.string("name") }
            detail = info.string("description")
            break
        }
        guard !pluginSkills(at: url, name: name).isEmpty else {
            throw DeskError("所选目录没有 Skill。请选择包含 SKILL.md 或 skills/<名称>/SKILL.md 的目录。")
        }
        return (name, detail)
    }
}
