import Foundation

extension Workspace {
    func preferences() throws -> [String:String] {
        var values = ["newTool":"", "sendKey":"enter", "appearance":"system", "density":"standard"]
        for row in try db.rows("SELECT key,value FROM preferences") where values[row.string("key")] != nil {
            values[row.string("key")] = row.string("value")
        }
        return values
    }

    func setPreference(_ input: Record) throws {
        let key = input.string("key")
        guard let value = input["value"] as? String else { throw DeskError("设置值无效。") }
        switch key {
        case "newTool":
            if !value.isEmpty {
                _ = try Adapter(profile:db.first("SELECT adapter FROM harnesses WHERE id=?",[value]))
            }
        case "sendKey":
            guard ["enter","multiline","command"].contains(value) else { throw DeskError("未知的发送快捷键。") }
        case "appearance":
            guard ["system","light","dark"].contains(value) else { throw DeskError("未知的外观。") }
        case "density":
            guard ["standard","compact"].contains(value) else { throw DeskError("未知的会话列表间距。") }
        default: throw DeskError("未知设置项。")
        }
        try db.execute("INSERT INTO preferences(key,value) VALUES(?,?) ON CONFLICT(key) DO UPDATE SET value=excluded.value",[key,value])
    }
}
