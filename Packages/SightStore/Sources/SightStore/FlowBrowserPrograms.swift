// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightActorsCore
import SightCore
import SightFlows

/// Finds the stored processes that ran a browser's program, whoever their connections are stored for: a browser's
/// helper that connects for macOS, or a renamed copy (store.md §15.8).
///
/// Each stored program is asked about by the pipeline's own rule. One thing is added to it. A process whose signature
/// was not read counts as a browser's where another at the same path was: a copy that was read once is then known on
/// every other day too.
enum FlowBrowserPrograms {
    /// The processes, by row, that have a connection outside any session with its far end, where the list says that
    /// their program's far ends are not kept.
    static func processes(of browsers: BrowserList, in connection: Database) throws -> [Int64] {
        let programs = try FlowRow.fetchAll(connection.cachedStatement(sql: StoreSQL.programs), [:])
        // Not a set: text that only looks the same is another path.
        let paths: [String] = try programs.filter { try !isKept($0, by: browsers) }.map { try $0.value("path") }
        guard !paths.isEmpty else { return [] }
        let found = try connection.cachedStatement(sql: StoreSQL.programProcesses)
        return try FlowRow.fetchAll(found, ["paths": FlowColumns.list(paths)]).compactMap { process in
            // The path is a browser's. Only a signature that says otherwise tells this process from it.
            guard try signing(process) == nil || !isKept(process, by: browsers) else { return nil }
            return try process.value("id")
        }
    }

    /// What the rule says of one program, by its own path and signature.
    private static func isKept(_ program: FlowRow, by browsers: BrowserList) throws -> Bool {
        let path = try ifReadable { try program.text("path", truncated: "path_truncated") }
        return try browsers.keepsFarEnds(
            ofProgramAt: path.map { .known($0) } ?? .unknown(.notReported),
            signing: signing(program).map { .known($0) } ?? .unknown(.notReported)
        )
    }

    private static func signing(_ program: FlowRow) throws -> SigningIdentity? {
        try ifReadable(program.signingIdentity)
    }

    /// A stored value, or `nil` where it is not there or this version cannot read it. Neither tells anything of a
    /// program, and one that cannot be read must not keep every other from being looked at.
    private static func ifReadable<Value>(_ read: () throws -> Value?) throws -> Value? {
        do {
            return try read()
        } catch is FlowValueRefusal {
            return nil
        } catch FlowRowRefusal.malformed {
            return nil
        }
    }
}

extension FlowColumns {
    /// A list to bind as one value, which the statement takes apart with `json_each`.
    static func list(_ values: some Encodable) throws -> String {
        guard let text = try String(bytes: JSONEncoder().encode(values), encoding: .utf8) else {
            throw FlowRowRefusal.malformed
        }
        return text
    }
}
