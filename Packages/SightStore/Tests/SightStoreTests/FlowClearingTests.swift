// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightFlows
@testable import SightStore
import Testing

/// How long the pipeline's clearings hold the store's writer when much is stored of the program that turns out a
/// browser (store.md §15.9).
struct FlowClearingTests {
    /// It is held to what the writer does, not to a clock. The first batch does the most, since the process and its
    /// places have the most rows then. The steps allowed are about a third over what it takes, which was half a second
    /// at the most where it was measured. How long a step takes differs with the shape, so each has its own number.
    @Test(arguments: [(ManyOfOneProgram.connections, 3_000_000), (250, 3_000_000), (1, 30_000_000)])
    func `a batch of clearings is short however much is stored`(places: Int, allowed: Int) async throws {
        let program = try await ManyOfOneProgram(places: places)
        let batch = try #require(try program.batches().first)
        let steps = try await WriterSteps.taken(by: program.fixture.flows.pool) {
            try await program.fixture.store.write(batch)
        }
        #expect(try await program.farEndsKept() == [["3996"]])
        #expect(steps < allowed)
        #expect(steps > allowed / 10, "the steps were counted")
    }
}

/// How long that is. It takes a minute and runs only when asked for:
///
///     SIGHT_MEASURE=flow-clearings swift test -c release -Xswiftc -enable-testing \
///         --package-path Packages/SightStore --filter FlowClearingMeasurementTests
///
/// It prints the figures recorded in docs/engineering/store.md §15.9.
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["SIGHT_MEASURE"] == "flow-clearings"))
struct FlowClearingMeasurementTests {
    @Test(.timeLimit(.minutes(10)), arguments: [ManyOfOneProgram.connections, 250, 1], [FlowLimits().clearings, 2000])
    func `clearing 4,096 connections of one process`(places: Int, clearings: Int) async throws {
        let program = try await ManyOfOneProgram(places: places)
        var held: [Double] = []
        var processor: [Double] = []
        var steps: [Int] = []
        for batch in try program.batches(limits: FlowLimits(clearings: clearings)) {
            try await steps.append(WriterSteps.taken(by: program.fixture.flows.pool) {
                let before = try StoreMeasurementTests.Usage.now().cpuSeconds
                let took = try await ContinuousClock().measure { try await program.fixture.store.write(batch) }
                try processor.append(StoreMeasurementTests.Usage.now().cpuSeconds - before)
                held.append(took / .seconds(1))
            })
        }
        #expect(try await program.farEndsKept() == [["0"]])
        #expect(steps.max() == steps.first)
        StoreMeasurementTests.report("""
        \(clearings) a batch, \(places) places, \(held.count) batches. Seconds: \(Self.summary(held)). Of the \
        processor: \(Self.summary(processor)). Steps: the first \(steps.first ?? 0), all \(steps.reduce(0, +))
        """)
    }

    private static func summary(_ seconds: [Double]) -> String {
        let figures = [seconds.first ?? 0, seconds.max() ?? 0, seconds.reduce(0, +)].map { String(format: "%.2f", $0) }
        return "the first \(figures[0]), the longest \(figures[1]), all \(figures[2])"
    }
}
