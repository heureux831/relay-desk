import CryptoKit
import Foundation
import SQLite3

typealias Record = [String: Any]

extension String {
    var nonempty: String? { isEmpty ? nil : self }
}

struct DeskError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

extension Dictionary where Key == String, Value == Any {
    func string(_ key: String) -> String { self[key] as? String ?? "" }
    func flag(_ key: String) -> Bool { (self[key] as? NSNumber)?.boolValue ?? false }
    func required(_ key: String, _ message: String) throws -> String {
        let value = string(key).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { throw DeskError(message) }
        return value
    }
}

func encoded(_ object: Any) throws -> String {
    String(decoding: try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]), as: UTF8.self)
}

func contentDigest(_ text: String) -> String {
    SHA256.hash(data:Data(text.utf8)).map { String(format:"%02x",$0) }.joined()
}

func strings(_ json: String) -> [String] {
    (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String] ?? []
}

func timestamp() -> Double { Date().timeIntervalSince1970 }
func identifier() -> String { UUID().uuidString.lowercased() }
func nullable(_ value: String) -> Any { value.isEmpty ? NSNull() as Any : value }

final class Database {
    private var connection: OpaquePointer?
    private let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    init(at url: URL) throws {
        guard sqlite3_open(url.path, &connection) == SQLITE_OK else {
            throw DeskError("无法打开会话数据库。")
        }
        sqlite3_busy_timeout(connection, 3000)
        try execute("PRAGMA foreign_keys = ON")
        _ = try rows("PRAGMA journal_mode = WAL")
        try transaction {
            try execute("""
                CREATE TABLE IF NOT EXISTS harnesses (
                  id TEXT PRIMARY KEY, name TEXT NOT NULL, adapter TEXT NOT NULL,
                  executable TEXT NOT NULL, model TEXT NOT NULL, arguments TEXT NOT NULL)
                """)
            try execute("""
                CREATE TABLE IF NOT EXISTS projects (
                  id TEXT PRIMARY KEY, name TEXT NOT NULL, path TEXT UNIQUE NOT NULL)
                """)
            try execute("""
                CREATE TABLE IF NOT EXISTS project_folders (
                  projectId TEXT NOT NULL REFERENCES projects(id) ON DELETE CASCADE, path TEXT NOT NULL,
                  PRIMARY KEY(projectId,path))
                """)
            try execute("""
                CREATE TABLE IF NOT EXISTS threads (
                  id TEXT PRIMARY KEY, projectId TEXT REFERENCES projects(id), title TEXT NOT NULL,
                  harnessId TEXT NOT NULL REFERENCES harnesses(id), permission TEXT NOT NULL,
                  updated REAL NOT NULL, sessionId TEXT NOT NULL DEFAULT '', sessionKey TEXT NOT NULL DEFAULT '')
                """)
            try execute("""
                CREATE TABLE IF NOT EXISTS memories (
                  id TEXT PRIMARY KEY, body TEXT NOT NULL, enabled INTEGER NOT NULL DEFAULT 1,
                  projectId TEXT REFERENCES projects(id) ON DELETE CASCADE, threadId TEXT REFERENCES threads(id) ON DELETE CASCADE,
                  updated REAL NOT NULL, CHECK(projectId IS NULL OR threadId IS NULL))
                """)
            try execute("CREATE INDEX IF NOT EXISTS memories_scope ON memories(enabled,projectId,threadId)")
            try execute("""
                CREATE TABLE IF NOT EXISTS messages (
                  id INTEGER PRIMARY KEY, threadId TEXT NOT NULL REFERENCES threads(id), role TEXT NOT NULL,
                  body TEXT NOT NULL, status TEXT NOT NULL, harness TEXT NOT NULL, permission TEXT NOT NULL,
                  skills TEXT NOT NULL, activity TEXT NOT NULL DEFAULT '[]', error TEXT NOT NULL DEFAULT '',
                  created REAL NOT NULL)
                """)
            try execute("CREATE INDEX IF NOT EXISTS message_thread ON messages(threadId, id)")
            try execute("""
                CREATE TABLE IF NOT EXISTS plugins (
                  id TEXT PRIMARY KEY, name TEXT NOT NULL, detail TEXT NOT NULL, path TEXT UNIQUE NOT NULL,
                  enabled INTEGER NOT NULL)
                """)
            try execute("""
                CREATE TABLE IF NOT EXISTS tasks (
                  id TEXT PRIMARY KEY, name TEXT NOT NULL, prompt TEXT NOT NULL, projectId TEXT REFERENCES projects(id),
                  harnessId TEXT NOT NULL REFERENCES harnesses(id), permission TEXT NOT NULL, cadence TEXT NOT NULL,
                  clock TEXT NOT NULL, enabled INTEGER NOT NULL, nextAt REAL NOT NULL,
                  lastThreadId TEXT REFERENCES threads(id), lastError TEXT NOT NULL DEFAULT '')
                """)
            try execute("""
                CREATE TABLE IF NOT EXISTS agents(
                  id TEXT PRIMARY KEY, harnessId TEXT NOT NULL REFERENCES harnesses(id), name TEXT NOT NULL,
                  remit TEXT NOT NULL DEFAULT '', boundary TEXT NOT NULL DEFAULT '', permission TEXT NOT NULL DEFAULT '',
                  tools TEXT, approval TEXT NOT NULL DEFAULT 'direct', builtin INTEGER NOT NULL DEFAULT 0,
                  enabled INTEGER NOT NULL DEFAULT 1)
                """)
            try execute("CREATE TABLE IF NOT EXISTS preferences(key TEXT PRIMARY KEY,value TEXT NOT NULL)")
            let threadColumns = try rows("PRAGMA table_info(threads)").map { $0.string("name") }
            if !threadColumns.contains("defaultAgentId") {
                try execute("ALTER TABLE threads ADD COLUMN defaultAgentId TEXT REFERENCES agents(id)")
            }
            if !threadColumns.contains("pinned") {
                try execute("ALTER TABLE threads ADD COLUMN pinned INTEGER NOT NULL DEFAULT 0")
            }
            if !threadColumns.contains("modelOverrides") {
                try execute("ALTER TABLE threads ADD COLUMN modelOverrides TEXT NOT NULL DEFAULT '{}'")
            }
            let messageColumns = try rows("PRAGMA table_info(messages)").map { $0.string("name") }
            for column in ["agentId","agentName","agentSnapshot","harnessId"] where !messageColumns.contains(column) {
                try execute("ALTER TABLE messages ADD COLUMN \(column) TEXT")
            }
            try execute("CREATE INDEX IF NOT EXISTS message_recent_models ON messages(harnessId,id) WHERE role='assistant' AND status='done'")
            try execute("""
                CREATE TABLE IF NOT EXISTS runs(
                  messageId INTEGER PRIMARY KEY REFERENCES messages(id), started REAL NOT NULL, elapsed REAL,
                  inputTokens INTEGER, outputTokens INTEGER, cacheRead INTEGER, cacheWrite INTEGER, reportedUSD REAL)
                """)
            try execute("CREATE INDEX IF NOT EXISTS run_start ON runs(started DESC,messageId DESC)")
            try execute("INSERT OR IGNORE INTO runs(messageId,started) SELECT id,created FROM messages WHERE role='assistant'")
        }
    }

    deinit { sqlite3_close(connection) }

    private func statement(_ sql: String, _ args: [Any]) throws -> OpaquePointer {
        var prepared: OpaquePointer?
        guard sqlite3_prepare_v2(connection, sql, -1, &prepared, nil) == SQLITE_OK, let stmt = prepared else {
            throw databaseError()
        }
        for (index, arg) in args.enumerated() {
            let position = Int32(index + 1)
            let result: Int32
            switch arg {
            case let text as String:
                result = text.withCString { sqlite3_bind_text(stmt, position, $0, Int32(text.utf8.count), transient) }
            case let number as NSNumber:
                switch String(cString:number.objCType) {
                case "f","d":
                    result = sqlite3_bind_double(stmt, position, number.doubleValue)
                case "Q" where number.uint64Value > UInt64(Int64.max):
                    sqlite3_finalize(stmt)
                    throw DeskError("整数超出 SQLite 可保存的范围。")
                default:
                    result = sqlite3_bind_int64(stmt, position, number.int64Value)
                }
            case is NSNull:
                result = sqlite3_bind_null(stmt, position)
            default:
                sqlite3_finalize(stmt)
                throw DeskError("数据库参数类型无法识别。")
            }
            guard result == SQLITE_OK else { sqlite3_finalize(stmt); throw databaseError() }
        }
        return stmt
    }

    private func databaseError() -> DeskError { DeskError(String(cString: sqlite3_errmsg(connection))) }

    func execute(_ sql: String, _ args: [Any] = []) throws {
        let stmt = try statement(sql, args)
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_step(stmt) == SQLITE_DONE else { throw databaseError() }
    }

    func rows(_ sql: String, _ args: [Any] = []) throws -> [Record] {
        let stmt = try statement(sql, args)
        defer { sqlite3_finalize(stmt) }
        var results: [Record] = []
        while true {
            switch sqlite3_step(stmt) {
            case SQLITE_ROW:
                var row: Record = [:]
                for index in 0..<sqlite3_column_count(stmt) {
                    let key = String(cString: sqlite3_column_name(stmt, index))
                    switch sqlite3_column_type(stmt, index) {
                    case SQLITE_TEXT:
                        let bytes = UnsafeBufferPointer(start: sqlite3_column_text(stmt, index), count: Int(sqlite3_column_bytes(stmt, index)))
                        row[key] = String(decoding: bytes, as: UTF8.self)
                    case SQLITE_INTEGER: row[key] = sqlite3_column_int64(stmt, index)
                    case SQLITE_FLOAT: row[key] = sqlite3_column_double(stmt, index)
                    default: row[key] = NSNull()
                    }
                }
                results.append(row)
            case SQLITE_DONE: return results
            default: throw databaseError()
            }
        }
    }

    func first(_ sql: String, _ args: [Any] = []) throws -> Record {
        guard let row = try rows(sql, args).first else { throw DeskError("此记录已不存在。") }
        return row
    }

    func transaction<T>(_ work: () throws -> T) throws -> T {
        try execute("BEGIN IMMEDIATE")
        do {
            let result = try work()
            try execute("COMMIT")
            return result
        } catch {
            try? execute("ROLLBACK")
            throw error
        }
    }
}
