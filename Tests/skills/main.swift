import Foundation

let files = FileManager.default
let root = files.temporaryDirectory.appendingPathComponent("relay-skills-" + identifier())
let pack = root.appendingPathComponent("pack")
let location = pack.appendingPathComponent("skills/example")
try files.createDirectory(at: location, withIntermediateDirectories: true)
defer { try? files.removeItem(at: root) }
let doc = "---\nname: \"example\"\ndescription: >\n  First line\n  second line\n---\nSkill body"
try doc.write(to: location.appendingPathComponent("SKILL.md"), atomically: true, encoding: .utf8)
let catalog = SkillCatalog(home: root)
let skill = catalog.inFolder(location, source: "test")[0]
precondition(skill.name == "example" && skill.detail == "First line second line")
let prompt = try skill.instructions()
precondition(prompt.contains("Skill body") && prompt.contains(location.lastPathComponent))
print("PASS  unit · Skill 元数据和执行指令")
try #"{"name":"Example pack","description":"Two sources"}"#.write(to: pack.appendingPathComponent("plugin.json"), atomically: true, encoding: .utf8)
let info = try catalog.pluginInfo(at: pack)
precondition(info.0 == "Example pack")
let record: Record = ["path": pack.path, "name": info.0, "enabled": true]
let discovered = catalog.discover(project: nil, plugins: [record, record])
precondition(discovered.count == 1 && discovered[0].source == "Example pack")
let off: Record = ["path": pack.path, "enabled": false]
precondition(catalog.discover(project: nil, plugins: [off]).isEmpty)
print("PASS  integration · 本地插件目录、启停和重复路径")

let invalid = pack.appendingPathComponent("skills/invalid/SKILL.md",isDirectory:true)
try files.createDirectory(at:invalid,withIntermediateDirectories:true)
precondition(catalog.pluginSkills(at:pack,name:"test").count == 1)
let full = String(repeating:"测",count:43_690) + "ab"
precondition(full.utf8.count == 131_072)
try full.write(to:skill.url,atomically:true,encoding:.utf8)
let accepted = try skill.instructions()
precondition(accepted.hasSuffix(full))
try (full + "c").write(to:skill.url,atomically:true,encoding:.utf8)
precondition((try? skill.instructions()) == nil)
try Data([0xff]).write(to:skill.url)
precondition((try? skill.instructions()) == nil)
print("PASS  技能普通文件、无效编码与 128 KiB 字节边界")
