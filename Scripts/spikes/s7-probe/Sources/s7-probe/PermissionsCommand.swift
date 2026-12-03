// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
import SQLite3

/// `permissions`: can the permission (TCC) databases be read as things stand?
///
/// Read-only. Grants nothing and asks for nothing. If a database opens, only totals per
/// permission type are printed, never which program holds what.
enum PermissionsCommand {
    static func run(_ options: Options) {
        let home = NSHomeDirectory()
        let user = home + "/Library/Application Support/com.apple.TCC"
        let system = "/Library/Application Support/com.apple.TCC"
        inspect(folder: user, label: "Per-user database (~/Library/Application Support/com.apple.TCC/TCC.db)")
        inspect(folder: system, label: "System database (/Library/Application Support/com.apple.TCC/TCC.db)")
        inspectDatabaseInUse()
        Out.section("How to read this")
        Out.note("A program started from a terminal is judged by the app responsible for it, usually")
        Out.note("the terminal. If that app has Full Disk Access, the databases open; if not, they do not.")
    }

    /// Where the per-user database really is: the file the user's own permission daemon holds
    /// open. Found with `libproc`, which may list the open files of a same-user process.
    private static func inspectDatabaseInUse() {
        let suffix = "/com.apple.TCC/TCC.db"
        var found = Set<String>()
        for pid in LibProc.allPIDs() {
            let entry = LibProc.entry(pid)
            guard entry.owner == .sameUser, entry.name == "tccd" else { continue }
            for path in LibProc.openFilePaths(pid) where path.hasSuffix(suffix) { found.insert(path) }
        }
        guard !found.isEmpty else {
            Out.section("Database the user's permission daemon holds open")
            Out.note("none found")
            return
        }
        for path in found.sorted() {
            let folder = String(path.dropLast("/TCC.db".count))
            inspect(folder: folder, label: "Database the user's permission daemon holds open: \(masked(path))")
            let home = NSHomeDirectory()
            Out.row("inside the home folder", path.hasPrefix(home + "/") ? "yes" : "no")
        }
    }

    /// Replaces identifiers that are specific to one Mac or one account.
    private static func masked(_ path: String) -> String {
        var text = path.replacingOccurrences(of: NSHomeDirectory(), with: "~")
        let pattern = "[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}"
        text = text.replacingOccurrences(of: pattern, with: "<UUID>", options: .regularExpression)
        return sanitized(text, limit: 200)
    }

    private static func inspect(folder: String, label: String) {
        Out.section(label)
        let path = folder + "/TCC.db"

        var information = stat()
        if lstat(path, &information) == 0 {
            Out.row("file metadata (lstat)", "readable, mode \(String(information.st_mode & 0o777, radix: 8)), "
                + "owned by \(OwnerClass.of(uid: information.st_uid).rawValue)")
        } else {
            Out.row("file metadata (lstat)", errnoName(errno))
        }

        if let directory = opendir(folder) {
            closedir(directory)
            Out.row("list the folder", "allowed")
        } else {
            Out.row("list the folder", errnoName(errno))
        }

        let descriptor = open(path, O_RDONLY)
        guard descriptor >= 0 else {
            Out.row("open for reading", errnoName(errno))
            return
        }
        close(descriptor)
        Out.row("open for reading", "allowed")
        readTotals(path: path)
    }

    private static func readTotals(path: String) {
        var database: OpaquePointer?
        guard sqlite3_open_v2(path, &database, SQLITE_OPEN_READONLY, nil) == SQLITE_OK, let database else {
            Out.row("open as a database", "failed")
            sqlite3_close(database)
            return
        }
        defer { sqlite3_close(database) }

        let columns = query(database, "PRAGMA table_info(access)", column: 1)
        Out.row("columns of the access table", columns.isEmpty ? "not readable" : columns.joined(separator: ", "))

        var statement: OpaquePointer?
        let sql = "SELECT service, auth_value, COUNT(*) FROM access GROUP BY service, auth_value ORDER BY service"
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK else {
            Out.row("read the access table", "failed")
            return
        }
        defer { sqlite3_finalize(statement) }
        var rows = 0
        var services = Set<String>()
        var allowed = 0
        var denied = 0
        while sqlite3_step(statement) == SQLITE_ROW {
            let service = sqlite3_column_text(statement, 0).map { String(cString: $0) } ?? "?"
            let value = sqlite3_column_int(statement, 1)
            let count = Int(sqlite3_column_int(statement, 2))
            rows += count
            services.insert(service)
            if value == 0 { denied += count } else { allowed += count }
        }
        Out.row("records", rows)
        Out.row("  not denied (auth_value other than 0)", allowed)
        Out.row("  denied (auth_value 0)", denied)
        Out.row("permission types present", services.count)
        Out.row("  names", services.sorted().map { sanitized($0, limit: 48) }.joined(separator: ", "))
    }

    private static func query(_ database: OpaquePointer, _ sql: String, column: Int32) -> [String] {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(statement) }
        var values: [String] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            if let text = sqlite3_column_text(statement, column) { values.append(String(cString: text)) }
        }
        return values
    }
}
