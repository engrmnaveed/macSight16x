// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightActorsCore
import SightActorsSessions
import SightCore
@testable import SightStore
import Testing

/// A store of the person's answers over a fresh database, with a clock moved by hand.
struct AnswerFixture: Sendable {
    let flows: FlowsDatabase
    let clock: ManualStoreClock
    let store: ProgramAnswerStore

    static func make(
        withGraph: Bool = false,
        build: String = "1",
        emptyLog: @escaping ProgramAnswerStore.EmptyLog = SightDatabase.truncateWAL
    ) async throws -> AnswerFixture {
        let flows = try await FlowsDatabase.make(withGraph: withGraph)
        let clock = ManualStoreClock(wall: Made.time(0))
        let store = try #require(ProgramAnswerStore(
            database: flows.database,
            build: build,
            clock: clock,
            emptyLog: emptyLog
        ))
        return AnswerFixture(flows: flows, clock: clock, store: store)
    }

    /// A made-up program, one for each number. No two have an identifier in common.
    static func program(_ number: Int = 1, team: String = "EXAMPLETM1") -> ProgramSignature {
        ProgramSignature(storedTeam: team, storedIdentifier: "com.example.helper-\(number)")!
    }

    /// Writes answers about the programs with these numbers in one transaction, past the store.
    func fill(_ numbers: Range<Int>, _ answer: PersonsAnswer) async throws {
        try await flows.pool.write { connection in
            for number in numbers {
                try connection.execute(
                    sql: "INSERT INTO program_answer VALUES (?, ?, ?, 0, '1')",
                    arguments: [
                        Self.program(number).team.untrusted,
                        Self.program(number).signingIdentifier.untrusted,
                        answer.storedCode,
                    ]
                )
            }
        }
    }

    /// Every row of the table, as text, in the order of the key.
    func rows() async throws -> [[String]] {
        try await flows.pool.read { connection in
            try Row.fetchAll(connection, sql: "SELECT * FROM program_answer ORDER BY team_id, signing_id").map { row in
                row.databaseValues.map { value in String.fromDatabaseValue(value) ?? "\(value)" }
            }
        }
    }

    /// Whether a clean-up after an answer that is gone is marked as owed.
    func owes() async throws -> Bool {
        try await flows.pool.read(ProgramAnswerStore.owes)
    }

    /// What a call was refused with, or `nil` if it was not.
    static func refusal(of call: () async throws -> Void) async -> AnswerRefusal? {
        do {
            try await call()
        } catch {
            let refusal = error as? AnswerRefusal
            #expect(refusal != nil, "\(error) is no refusal")
            return refusal
        }
        return nil
    }

    /// How often some text stands in the database's file and in its log, read as bytes.
    static func copies(of text: String, in database: URL) throws -> (file: Int, log: Int) {
        let path = database.path(percentEncoded: false)
        let part = Data(text.utf8)
        func count(at path: String) throws -> Int {
            guard FileManager.default.fileExists(atPath: path) else { return 0 }
            let data = try Data(contentsOf: URL(filePath: path))
            var found = 0
            var from = data.startIndex
            while let range = data.range(of: part, in: from ..< data.endIndex) {
                found += 1
                from = range.upperBound
            }
            return found
        }
        return try (count(at: path), count(at: path + "-wal"))
    }
}
