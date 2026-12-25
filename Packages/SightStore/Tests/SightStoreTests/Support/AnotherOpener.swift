// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
@testable import SightStore

/// What another that has the database's file open does to it, as a second copy of Sight that dies before it could
/// rebuild or clean up. Each write has a connection of its own, which SQLite tells from the store's as it would
/// another process's.
struct AnotherOpener: Sendable {
    let url: URL

    /// Erases the connection history, which leaves every name in the files and the mark that says so.
    func erase() throws {
        try write(Self.erase)
    }

    /// Takes every answer back, which leaves copies of them and the mark that says so.
    func eraseAnswers() throws {
        try write { connection in
            try connection.execute(sql: StoreSQL.answersErase)
            try ProgramAnswerStore.oweForWhatIsGone(connection)
        }
    }

    /// Changes the file and deletes nothing.
    func writeSomethingElse() throws {
        try write { try $0.execute(sql: "CREATE TABLE another_program (id INTEGER PRIMARY KEY) STRICT") }
    }

    /// The statements of an erase, in a transaction of whoever calls it.
    static func erase(_ connection: Database) throws {
        try connection.execute(sql: StoreSQL.eraseFlows)
        try SightDatabase.oweCompaction(connection, for: .cleared)
    }

    /// Runs one write transaction, and ends. It `waits` some seconds for another that writes, or is refused at once.
    func write(waits: Bool = true, _ work: (Database) throws -> Void) throws {
        var configuration = SightDatabase.configuration(checksReferences: false)
        if !waits {
            configuration.busyMode = .immediateError
        }
        let queue = try DatabaseQueue(path: url.path(percentEncoded: false), configuration: configuration)
        try queue.write(work)
        try queue.close()
    }
}
