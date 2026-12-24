// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
@testable import SightFlows
import SightNet
import Testing

/// Measures how long the pipeline takes to learn who made the connections of sixty processes that are due at one
/// moment, from a real session service that holds 1,500. It is only meaningful in a release build, so it runs only when
/// asked for:
///
///     SIGHT_MEASURE=flow-answers swift test -c release -Xswiftc -enable-testing \
///         --package-path Packages/SightFlows --filter FlowPipelineAnswerCostTests
///
/// The results are printed; the figures in docs/engineering/store.md §15.9 come from this test.
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["SIGHT_MEASURE"] == "flow-answers"))
struct FlowPipelineAnswerCostTests {
    private static let rounds = 50

    /// The time from the moment they are due until the pipeline has the last answer, looked at every millisecond.
    @Test func `sixty answers`() async throws {
        let lines = ServiceLines(inside: 1000, outside: 498)
        #expect(lines.records.count == 1500)
        var took: [Double] = []
        for _ in 0 ..< Self.rounds {
            let (service, _) = try await lines.service()
            let rig = PipelineRig(over: service)
            await rig.pipeline.start()
            try await rig.eventually("The provider is read") { await rig.isLive() }
            // The ends of the lines, each with its ten above it, and the shell's own.
            let due = lines.inside.suffix(30) + lines.outside.suffix(30)
            for (number, process) in due.enumerated() {
                var flow = MadeFlow(number + 1, nil)
                flow.process = process
                rig.provider.send(.appeared(flow.record()))
            }
            try await rig.eventually("All are held") { await rig.nextDue() != nil }
            #expect(await !rig.pipeline.core.asks.isEmpty)

            let start = ContinuousClock.now
            await rig.clock.advance(by: rig.pipeline.core.limits.firstAsk)
            try await rig.eventually("All are answered") { await rig.pipeline.core.asks.isEmpty }
            took.append((ContinuousClock.now - start) / .milliseconds(1))

            await rig.stop()
            await service.stop()
        }
        took.sort()
        print(String(
            format: "60 answers, 1,500 processes held, %d rounds: median %.1f ms, longest %.1f ms",
            Self.rounds, took[took.count / 2], took[took.count - 1]
        ))
    }

    /// One process's records alone, for a line as long as is followed.
    @Test func `the records of a line`() {
        var table: [ObservedProcess] = []
        var parent = SeamProcess.launchd
        for index in 0 ..< 1500 {
            var record = MadeProcess(pid: Int32(1000 + index)).record(at: 0)
            record.parent = .known(index.isMultiple(of: 40) ? SeamProcess.launchd : parent)
            table.append(record)
            parent = record.key
        }
        let snapshot = ProcessSnapshot(table)
        let last = table[1479].key
        var count = 0
        let took = ContinuousClock().measure {
            for _ in 0 ..< 10000 {
                count += snapshot.records(along: last).count
            }
        }
        print(String(
            format: "records(along:): %.1f µs for %d records", took / .microseconds(1) / 10000, count / 10000
        ))
    }
}
