import Foundation

let root = FileManager.default.temporaryDirectory.appendingPathComponent("relay-db-" + identifier())
try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: root) }
let file = root.appendingPathComponent("fixture.sqlite3")
do {
    let null: Any = nullable("")
    precondition(null is NSNull && nullable("x") as? String == "x")
    let serialized = try encoded(["中文", "a\nb", "\""])
    precondition(strings(serialized) == ["中文", "a\nb", "\""])
    print("PASS  unit · SQLite 值与 JSON 往返")
    let db = try Database(at: file)
    try db.execute("INSERT INTO projects VALUES(?,?,?)", ["p", "带引号'的项目", "/tmp/example"])
    do {
        try db.transaction {
            try db.execute("UPDATE projects SET name='unsaved' WHERE id='p'")
            try db.execute("INSERT INTO projects VALUES('duplicate','x','/tmp/example')")
        }
        fatalError("未回滚")
    } catch {}
}
let reopened = try Database(at: file)
let row = try reopened.first("SELECT name FROM projects WHERE id=?", ["p"])
precondition(row.string("name") == "带引号'的项目")
print("PASS  integration · SQLite 事务回滚和重新打开")
