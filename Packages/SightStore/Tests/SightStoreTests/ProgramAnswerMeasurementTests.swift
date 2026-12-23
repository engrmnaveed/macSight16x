// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightActorsSessions
@testable import SightStore
import Testing

/// How often an answer that was taken back leaves a copy of itself in the unused part of a page, which only rebuilding
/// the file clears. It runs only when asked for:
///
///     SIGHT_MEASURE=answers swift test --package-path Packages/SightStore --filter ProgramAnswerMeasurementTests
///
/// It prints the figures recorded in docs/engineering/store.md §16.
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["SIGHT_MEASURE"] == "answers"))
struct ProgramAnswerMeasurementTests {
    private static let part = "said-only-of-this-program"
    private static let lengths = [0, 5, 60, 150, 190]

    private static func program(_ number: Int, round: Int) throws -> ProgramSignature {
        let end = String(repeating: "x", count: lengths[(number * 7 + round) % lengths.count])
        return try #require(ProgramSignature(storedTeam: "ONLYANSWER", storedIdentifier: "com.\(number).\(part)\(end)"))
    }

    /// Answers about 300 made-up programs with identifiers of many lengths, given and taken back in random order.
    @Test(.timeLimit(.minutes(10))) func `what twelve hundred changes leave`() async throws {
        var random = SeededGenerator(state: 28)
        for round in 0 ..< 6 {
            let fixture = try await AnswerFixture.make()
            let url = fixture.flows.database.url
            var kept: Set<Int> = []
            var (takenBack, leftOne, most) = (0, 0, 0)
            for _ in 0 ..< 1200 {
                let number = Int.random(in: 0 ..< 300, using: &random)
                let program = try Self.program(number, round: round)
                if kept.contains(number), Int.random(in: 0 ..< 3, using: &random) > 0 {
                    try await fixture.store.takeBack(program)
                    kept.remove(number)
                    takenBack += 1
                    let own = try AnswerFixture.copies(of: "com.\(number).\(Self.part)", in: url)
                    #expect(own.log == 0)
                    leftOne += own.file > 0 ? 1 : 0
                    most = try max(most, AnswerFixture.copies(of: Self.part, in: url).file - kept.count)
                } else if kept.count < AnswerLimits.answers {
                    try await fixture.store.keep(.app, for: program)
                    kept.insert(number)
                }
            }
            StoreMeasurementTests.report(
                "\(takenBack) taken back, \(leftOne) of them left a copy; at most \(most) old copies in the file"
            )
            #expect(try await fixture.store.eraseAll() == .done)
            #expect(try AnswerFixture.copies(of: Self.part, in: url) == (0, 0))
        }
    }
}
