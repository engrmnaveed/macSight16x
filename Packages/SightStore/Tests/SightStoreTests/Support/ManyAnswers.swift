// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightActorsSessions
@testable import SightStore
import Testing

/// Answers about 300 made-up programs with identifiers of many lengths, given and taken back in random order. Rows of
/// many sizes that come and go make SQLite move others between pages, and an old copy can stay where one was.
struct ManyAnswers {
    /// A part of every identifier, which stands nowhere else in a database.
    static let part = "said-only-of-this-program"
    private static let lengths = [0, 5, 60, 150, 190]

    /// What the file and its log hold right after a take-back.
    struct Left {
        /// Copies of the identifier that was taken back.
        let own: Int
        /// Copies of any identifier that has no answer now, that one included.
        let gone: Int
        /// Copies beyond the first of an identifier that has an answer.
        let spare: Int
    }

    let seed: UInt64
    let steps: Int

    private func program(_ number: Int) throws -> ProgramSignature {
        let length = Self.lengths[(number * 7 + Int(seed % 5)) % Self.lengths.count]
        let end = String(repeating: "x", count: length)
        return try #require(ProgramSignature(
            storedTeam: "ONLYANSWER",
            storedIdentifier: "com.\(number).\(Self.part)\(end)"
        ))
    }

    /// The program of each copy in a database's file and log, by its number. One whose number is gone, since its first
    /// bytes were written over, is -1.
    private static func copies(in url: URL) throws -> [Int] {
        let path = url.path(percentEncoded: false)
        let part = Data(part.utf8)
        return try [path, path + "-wal"].flatMap { file -> [Int] in
            guard FileManager.default.fileExists(atPath: file) else { return [] }
            let data = try Data(contentsOf: URL(filePath: file))
            var numbers: [Int] = []
            var from = data.startIndex
            while let range = data.range(of: part, in: from ..< data.endIndex) {
                // The bytes before it need not be text, so each is taken as the character of its own number.
                let before = data[max(data.startIndex, range.lowerBound - 8) ..< range.lowerBound]
                let text = String(before.map { Character(Unicode.Scalar($0)) })
                numbers.append(text.firstMatch(of: #/com\.(\d+)\.$/#).flatMap { Int($0.output.1) } ?? -1)
                from = range.upperBound
            }
            return numbers
        }
    }

    /// Runs the changes, each take-back as the caller does it, and says after each of those what it left.
    func play(
        on fixture: AnswerFixture,
        takingBack: (ProgramSignature) async throws -> Void,
        then look: (Left) -> Void
    ) async throws {
        var random = SeededGenerator(state: seed)
        var kept: Set<Int> = []
        for _ in 0 ..< steps {
            let number = Int.random(in: 0 ..< 300, using: &random)
            if kept.contains(number), Int.random(in: 0 ..< 3, using: &random) > 0 {
                try await takingBack(program(number))
                kept.remove(number)
                let copies = try Self.copies(in: fixture.flows.database.url)
                let gone = copies.count { !kept.contains($0) }
                look(Left(own: copies.count { $0 == number }, gone: gone, spare: copies.count - gone - kept.count))
            } else if kept.count < AnswerLimits.answers {
                try await fixture.store.keep(.app, for: program(number))
                kept.insert(number)
            }
        }
    }
}
