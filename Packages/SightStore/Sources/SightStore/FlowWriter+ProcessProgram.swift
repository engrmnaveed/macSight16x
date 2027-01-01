// SPDX-License-Identifier: Apache-2.0

import GRDB
import SightFlows

/// The program each process ran, as its row has it, and what follows from it for where the process connects outside any
/// session (store.md §15.7).
extension FlowWriter {
    /// Teaches a process's row what another word about the process knows of its program: each fact that nobody had
    /// given, and only from a word that has what the row does, and the same. A process can run another program in its
    /// own place, and what the row says must never be of two.
    mutating func teachProgram(of process: FlowProcess, id: Int64, signingOnly: Bool = false) throws {
        guard let stored = try programs[id] ?? storedProgram(ofProcess: id) else { return }
        programs[id] = stored
        let learnsPath = !signingOnly && process.path.isKnown && !stored.path.isKnown
        let learnsSigning = process.signing.isKnown && !stored.signing.isKnown
        guard learnsPath || learnsSigning, process.program.covers(stored) else { return }
        let row: FlowColumns = ["id": id]
        if learnsPath {
            try connection.cachedStatement(sql: StoreSQL.processPathLearn)
                .execute(arguments: (process.pathColumns + row).arguments)
        }
        if learnsSigning {
            try connection.cachedStatement(sql: StoreSQL.processSigningLearn)
                .execute(arguments: (process.signingColumns + row).arguments)
        }
        programs[id] = try storedProgram(ofProcess: id)
    }

    /// The program on a process's row, or `nil` where this version cannot read it whole.
    private func storedProgram(ofProcess id: Int64) throws -> FlowProgram? {
        let statement = try connection.cachedStatement(sql: StoreSQL.processProgram)
        guard let row = try FlowRow.fetchOne(statement, ["id": id]) else { throw FlowRowRefusal.missing }
        return try row.program()
    }

    /// Whether the row of a connection's process has the program that the connection's answer names. The row has one
    /// program, the first, and a clearing finds the process by it: a list that names a second one later would not find
    /// what that one did. Nor is a row enough by which the program counts as unread: the next clearing goes by it.
    func rowHasProgram(of process: FlowProcess, id: Int64?) -> Bool {
        guard let stored = id.flatMap({ programs[$0] }), stored.covers(process.program) else { return false }
        return memory.browsers?.countsAsUnread(stored) != true
    }
}

private extension FlowRow {
    /// The program on a process's row, for the writer alone, or `nil` where its path or its signature is damaged. Such
    /// a row vouches for nothing, so no far end is kept by it, and nothing is written over it. A clearing must not read
    /// it so: it would miss a browser (`FlowBrowserPrograms`).
    func program() throws -> FlowProgram? {
        do {
            guard try hasProgramMarks("") else { return nil }
            return try FlowProgram(
                path: text("path", truncated: "path_truncated").map { .known($0) } ?? .unknown(.notReported),
                signing: signingIdentity().map { .known($0) } ?? .unknown(.notReported)
            )
        } catch is FlowValueRefusal {
            return nil
        } catch is FlowRowRefusal {
            return nil
        }
    }
}
