// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightActorsCore
import SightActorsSessions
@testable import SightStore
import Testing

/// Answers about 300 made-up programs with identifiers of many lengths, given, changed and taken back in random order.
/// Rows of many sizes that come and go make SQLite move others between pages, and an old copy can stay where one was.
struct ManyAnswers {
    /// How an answer is changed or taken back.
    enum Way: CaseIterable {
        /// As the store does it.
        case store
        /// The old row deleted, the new one written if there is one, the log emptied, and no more.
        case deletionAlone
    }

    /// What the file and its log hold right after an answer was changed or taken back.
    struct Left {
        let isTakeBack: Bool
        /// Copies of the row that just went.
        let own: Int
        /// Copies of any row that is not in the table now, that one included.
        let gone: Int
        /// Copies beyond the first of a row that is.
        let spare: Int
        let milliseconds: Double
    }

    /// The middle of every identifier, and of every build. Neither stands anywhere else in a database.
    static let program = "said-only-of-this-program"
    static let build = "90909090"
    private static let lengths = [0, 5, 60, 150, 190]

    let seed: UInt64
    let steps: Int

    /// A text that says its number on both sides of its middle, since a copy can be written over from either end.
    private static func text(_ number: Int, around middle: String) -> String {
        ".\(number).\(middle).\(number)."
    }

    /// The number of each such text in a database's file and log. One that has neither of its two numbers whole is -1.
    private static func numbers(around middle: String, in url: URL) throws -> [Int] {
        let path = url.path(percentEncoded: false)
        return try [path, path + "-wal"].flatMap { file -> [Int] in
            guard FileManager.default.fileExists(atPath: file) else { return [] }
            let data = try Data(contentsOf: URL(filePath: file))
            var numbers: [Int] = []
            var from = data.startIndex
            while let range = data.range(of: Data(middle.utf8), in: from ..< data.endIndex) {
                // The bytes around it need not be text, so each is taken as the character of its own number.
                let before = String(data[..<range.lowerBound].suffix(8).map { Character(Unicode.Scalar($0)) })
                let after = String(data[range.upperBound...].prefix(8).map { Character(Unicode.Scalar($0)) })
                let number = before.firstMatch(of: #/\.([0-9]+)\.$/#)?.output.1
                    ?? after.firstMatch(of: #/^\.([0-9]+)\./#)?.output.1
                numbers.append(number.flatMap { Int($0) } ?? -1)
                from = range.upperBound
            }
            return numbers
        }
    }

    private func program(_ number: Int) throws -> ProgramSignature {
        let length = Self.lengths[(number * 7 + Int(seed % 5)) % Self.lengths.count]
        return try #require(ProgramSignature(
            storedTeam: "ONLYANSWER",
            storedIdentifier: "com" + Self.text(number, around: Self.program) + String(repeating: "x", count: length)
        ))
    }

    /// Deletes the row of a program, writes another in its place if there is one, and empties the log.
    private static func replaceAlone(
        _ program: ProgramSignature,
        withBuild build: String?,
        in fixture: AnswerFixture
    ) async throws {
        let (team, identifier) = (program.team.untrusted, program.signingIdentifier.untrusted)
        try await fixture.flows.pool.write { connection in
            try connection.execute(sql: StoreSQL.answerTakeBack, arguments: ["team_id": team, "signing_id": identifier])
            if let build {
                try connection.execute(
                    sql: "INSERT INTO program_answer VALUES (?, ?, 0, 0, ?)",
                    arguments: [team, identifier, build]
                )
            }
        }
        #expect(try await fixture.flows.pool.barrierWriteWithoutTransaction(SightDatabase.truncateWAL))
    }

    /// Runs the steps, and says after each that made a row go what it left. Each answer has a build of its own, and by
    /// that its row is known.
    func play(on fixture: AnswerFixture, by way: Way = .store, _ look: (Left) -> Void) async throws {
        var random = SeededGenerator(state: seed)
        // The step that gave each program the answer it has.
        var kept: [Int: Int] = [:]
        for step in 0 ..< steps {
            let number = Int.random(in: 0 ..< 300, using: &random)
            let earlier = kept[number]
            let isTakeBack = earlier != nil && Int.random(in: 0 ..< 3, using: &random) > 0
            guard earlier != nil || kept.count < AnswerLimits.answers else { continue }

            let build = isTakeBack ? nil : Self.text(step, around: Self.build)
            let began = ContinuousClock.now
            switch way {
            case .deletionAlone:
                try await Self.replaceAlone(program(number), withBuild: build, in: fixture)
            case .store:
                let database = fixture.flows.database
                let store = try #require(ProgramAnswerStore(database: database, build: build ?? "1"))
                if isTakeBack {
                    try await store.takeBack(program(number))
                } else {
                    try await store.keep(.app, for: program(number))
                }
            }
            let milliseconds = (ContinuousClock.now - began) / .milliseconds(1)
            kept[number] = isTakeBack ? nil : step

            guard let earlier else { continue }
            let rows = try Self.numbers(around: Self.build, in: fixture.flows.database.url)
            let programs = try Self.numbers(around: Self.program, in: fixture.flows.database.url)
            let now = Set(kept.values)
            look(Left(
                isTakeBack: isTakeBack,
                own: rows.count { $0 == earlier },
                gone: max(rows.count { !now.contains($0) }, programs.count { kept[$0] == nil }),
                spare: rows.count { now.contains($0) } - kept.count,
                milliseconds: milliseconds
            ))
        }
    }
}
