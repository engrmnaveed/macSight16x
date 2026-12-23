// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightActorsSessions
@testable import SightStore
import Testing

/// How often changing an answer or taking it back leaves a copy of one that is gone, with the clean-up that both owe
/// and with the deletion alone, and what the clean-up costs. It runs only when asked for:
///
///     SIGHT_MEASURE=answers swift test --package-path Packages/SightStore --filter ProgramAnswerMeasurementTests
///
/// It prints the figures recorded in docs/engineering/store.md §16.
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["SIGHT_MEASURE"] == "answers"))
struct ProgramAnswerMeasurementTests {
    @Test(.timeLimit(.minutes(20)), arguments: ManyAnswers.Way.allCases)
    func `what twelve hundred steps leave, six times over`(way: ManyAnswers.Way) async throws {
        var all: [ManyAnswers.Left] = []
        for seed in 28 ..< UInt64(34) {
            let fixture = try await AnswerFixture.make()
            try await ManyAnswers(seed: seed, steps: 1200).play(on: fixture, by: way) { all.append($0) }
            try await fixture.store.eraseAll()
            #expect(try AnswerFixture.copies(of: ManyAnswers.program, in: fixture.flows.database.url) == (0, 0))
        }
        let times = all.map(\.milliseconds).sorted()
        StoreMeasurementTests.report("""
        \(way): \(all.count { $0.isTakeBack }) taken back, \(all.count { !$0.isTakeBack }) changed; \
        \(all.count { $0.own > 0 }) left a copy of their own; after \(all.count { $0.gone > 0 }) there was one of an \
        answer that is gone, after \(all.count { $0.spare > 0 }) a second one of an answer that is kept; median \
        \(String(format: "%.1f", times[times.count / 2])) ms each
        """)
    }
}
