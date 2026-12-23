// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightActorsCore
import SightActorsSessions
@testable import SightStore
import Testing

/// How often deleting an answer leaves a copy of one that is gone in the unused part of a page, with the clean-up that
/// a take-back owes and without it, and what the clean-up costs. It runs only when asked for:
///
///     SIGHT_MEASURE=answers swift test --package-path Packages/SightStore --filter ProgramAnswerMeasurementTests
///
/// It prints the figures recorded in docs/engineering/store.md §16.
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["SIGHT_MEASURE"] == "answers"))
struct ProgramAnswerMeasurementTests {
    /// What the runs left, all together.
    private struct Total {
        var takenBack = 0
        var own = 0
        var gone = 0
        var spare = 0
        var milliseconds: [Double] = []

        mutating func add(_ left: ManyAnswers.Left) {
            takenBack += 1
            own += left.own > 0 ? 1 : 0
            gone += left.gone > 0 ? 1 : 0
            spare += left.spare > 0 ? 1 : 0
        }

        var line: String {
            let sorted = milliseconds.sorted()
            let median = sorted.isEmpty ? 0 : sorted[sorted.count / 2]
            return "\(takenBack) taken back; \(own) left a copy of that answer; after \(gone) there was a copy of an "
                + "answer that is gone, after \(spare) a second one of an answer that is kept; median "
                + "\(String(format: "%.1f", median)) ms each"
        }
    }

    /// Deletes the row and empties the log, and no more.
    private static func deleteAlone(_ program: ProgramSignature, in fixture: AnswerFixture) async throws {
        try await fixture.flows.pool.write { connection in
            try connection.execute(
                sql: "DELETE FROM program_answer WHERE team_id = ? AND signing_id = ?",
                arguments: [program.team.untrusted, program.signingIdentifier.untrusted]
            )
        }
        #expect(try await fixture.flows.pool.barrierWriteWithoutTransaction(SightDatabase.truncateWAL))
    }

    @Test(.timeLimit(.minutes(20)), arguments: [false, true])
    func `what twelve hundred changes leave, six times over`(isCleaned: Bool) async throws {
        var total = Total()
        for seed in 28 ..< UInt64(34) {
            let fixture = try await AnswerFixture.make()
            var times: [Double] = []
            try await ManyAnswers(seed: seed, steps: 1200).play(on: fixture, takingBack: { program in
                let began = ContinuousClock.now
                if isCleaned {
                    try await fixture.store.takeBack(program)
                } else {
                    try await Self.deleteAlone(program, in: fixture)
                }
                times.append((ContinuousClock.now - began) / .milliseconds(1))
            }, then: { total.add($0) })
            total.milliseconds += times
            try await fixture.store.eraseAll()
            #expect(try AnswerFixture.copies(of: ManyAnswers.part, in: fixture.flows.database.url) == (0, 0))
        }
        StoreMeasurementTests.report((isCleaned ? "With the clean-up: " : "Deleting alone: ") + total.line)
    }
}
