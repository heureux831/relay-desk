import Foundation

extension Workspace {
    func addProject(_ folder: URL) throws -> String { try addProject([folder]) }

    func addProject(_ folders: [URL]) throws -> String {
        let paths = try folderPaths(folders)
        guard let primary = paths.first else { throw DeskError("请选择项目文件夹。") }
        return try db.transaction {
            try db.execute("INSERT OR IGNORE INTO projects(id,name,path) VALUES(?,?,?)",
                           [identifier(), URL(fileURLWithPath:primary).lastPathComponent, primary])
            let id = try db.first("SELECT id FROM projects WHERE path=?", [primary]).string("id")
            try attachPaths(Array(paths.dropFirst()), to:id)
            return id
        }
    }

    private func folderPaths(_ folders: [URL]) throws -> [String] {
        try folders.map { url in
            let path = url.standardizedFileURL.resolvingSymlinksInPath()
            guard (try? path.resourceValues(forKeys:[.isDirectoryKey]).isDirectory) == true else {
                throw DeskError("文件夹不存在或无法访问：\(path.path)")
            }
            return path.path
        }
    }

    func projectsWithFolders() throws -> [Record] {
        var extras: [String:[String]] = [:]
        for row in try db.rows("SELECT projectId,path FROM project_folders ORDER BY rowid") {
            extras[row.string("projectId"),default:[]].append(row.string("path"))
        }
        return try db.rows("SELECT * FROM projects ORDER BY rowid DESC").map { row in
            var project = row
            project["folders"] = [row.string("path")] + (extras[row.string("id")] ?? [])
            return project
        }
    }

    func projectPaths(_ id: String) throws -> [String] {
        if id.isEmpty { return [] }
        let primary = try db.first("SELECT path FROM projects WHERE id=?", [id]).string("path")
        let extra = try db.rows("SELECT path FROM project_folders WHERE projectId=? ORDER BY rowid", [id])
        return [primary] + extra.map { $0.string("path") }
    }

    func attachFolders(_ folders: [URL], to id: String) throws {
        let paths = try folderPaths(folders)
        try db.transaction { try attachPaths(paths, to:id) }
    }

    private func attachPaths(_ paths: [String], to id: String) throws {
        let primary = try db.first("SELECT path FROM projects WHERE id=?", [id]).string("path")
        for path in paths where path != primary {
            try db.execute("INSERT OR IGNORE INTO project_folders(projectId,path) VALUES(?,?)", [id,path])
        }
    }

    func changeProjectFolder(_ input: Record, makePrimary: Bool) throws {
        let id = try input.required("id","请选择项目。"), path = input.string("path")
        try db.transaction {
            let paths = try projectPaths(id)
            guard let primary = paths.first, paths.dropFirst().contains(path) else {
                throw DeskError("请选择附加文件夹。如要移出主文件夹，请先指定新的主目录。")
            }
            if makePrimary {
                _ = try checkedFolder(path)
                guard try db.rows("SELECT id FROM projects WHERE path=? AND id!=?", [path,id]).isEmpty else {
                    throw DeskError("此文件夹已是另一个项目的主目录。")
                }
                try db.execute("UPDATE projects SET path=? WHERE id=?", [path,id])
            }
            try db.execute("DELETE FROM project_folders WHERE projectId=? AND path=?", [id,path])
            if makePrimary { try attachPaths([primary], to:id) }
        }
    }

    private func checkedFolder(_ path: String) throws -> URL {
        let url = URL(fileURLWithPath:path,isDirectory:true)
        guard try folderPaths([url]).first == path else {
            throw DeskError("文件夹位置已改变，请重新选择：\(path)")
        }
        return url
    }

    func projectFolder(_ id: String) throws -> URL? {
        guard !id.isEmpty else { return nil }
        return try checkedFolder(db.first("SELECT path FROM projects WHERE id=?", [id]).string("path"))
    }

    func turnFolders(_ project: String, route: TurnRoute) throws -> [String] {
        let paths = try projectPaths(project)
        let kind = Adapter(rawValue:route.profile.string("adapter"))!
        let used = kind.multipleFolders ? paths : Array(paths.prefix(1))
        for path in used { _ = try checkedFolder(path) }
        return used
    }
}
