// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightFlows
import SightNet
@testable import SightStore
import Testing

/// Runs, how far they were read, gaps and minutes of coverage (store.md §15.7).
struct FlowStoreRunTests {
    private func progress(
        _ run: FlowRunID,
        readThrough: Double,
        latestLook: Double? = nil,
        ended: Double? = nil
    ) throws -> FlowRunProgress {
        try FlowRunProgress(
            run: run,
            of: FlowStoreFixture.looksRun,
            readThrough: Made.time(readThrough),
            latestLook: latestLook.map(Made.time),
            ended: ended.map(Made.time)
        )
    }

    @Test func `a run is read back as it was opened, read through its own start`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let runs = try await fixture.store.unfinishedRuns()
        #expect(runs.map(\.id) == [fixture.looks, fixture.exact])
        #expect(runs.map(\.run) == [FlowStoreFixture.looksRun, FlowStoreFixture.exactRun])
        #expect(runs.map(\.progress.readThrough) == [Made.time(0), Made.time(0)])
        #expect(runs.allSatisfy { $0.progress.latestLook == nil && $0.progress.ended == nil })
        #expect(try await fixture.store.latestRun(of: .contentFilter)?.id == fixture.exact)
        #expect(try await fixture.store.latestRun(of: .demo) == nil)
    }

    @Test func `demo mode's runs and gaps are never stored`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let run = try FlowRun(capabilities: .demo, started: Made.time(0), streamOffset: 0, offsetSettled: true)
        await #expect(throws: FlowSinkError.refused) { try await fixture.store.openRun(run) }
        let gap = try #require(ObservationGap(from: Made.time(0), to: Made.time(1), reason: .fellBehind))
        let batch = try FlowBatch(gaps: [FlowGap(source: .demo, stream: .connections, gap: gap)])
        #expect(try await fixture.refusal(of: batch) == "demoSource")
        #expect(try await fixture.rows("SELECT count(*) FROM flow_run WHERE source = 2") == [["0"]])
    }

    @Test func `the contact history begins at the earliest run opened`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let since = "SELECT contacts_since FROM flow_progress"
        #expect(try await fixture.rows(since) == [["0.0"]])
        for (started, expected) in [(60.0, "0.0"), (-60, "-60.0"), (0, "-60.0")] {
            _ = try await fixture.store.openRun(FlowRun(
                capabilities: .sampling,
                started: Made.time(started),
                streamOffset: 0,
                offsetSettled: true
            ))
            #expect(try await fixture.rows(since) == [[expected]])
        }
    }

    @Test func `how far a run was read never goes back, and its end is never before it`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let steps: [(FlowRunProgress, [Double?])] = try [
            (progress(fixture.looks, readThrough: 10), [10, nil, nil]),
            (progress(fixture.looks, readThrough: 20, latestLook: 18), [20, 18, nil]),
            (progress(fixture.looks, readThrough: 15, latestLook: 12), [20, 18, nil]),
            (progress(fixture.looks, readThrough: 20), [20, 18, nil]),
            (progress(fixture.looks, readThrough: 20, ended: 19), [20, 18, 20]),
            (progress(fixture.looks, readThrough: 25), [25, 18, 25]),
            (progress(fixture.looks, readThrough: 25, ended: 30), [25, 18, 30]),
            (progress(fixture.looks, readThrough: 25, ended: 26), [25, 18, 30]),
        ]
        for (step, (progress, expected)) in steps.enumerated() {
            try await fixture.store.write(FlowBatch(runs: [progress]))
            let run = try #require(try await fixture.store.latestRun(of: .sampling))
            let stored = [run.progress.readThrough, run.progress.latestLook, run.progress.ended]
            #expect(stored == expected.map { $0.map(Made.time) }, "step \(step)")
        }
        #expect(try await fixture.store.unfinishedRuns().map(\.id) == [fixture.exact])
    }

    @Test func `progress of a run the store does not have, or a look of one that has none, is refused`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let missing = FlowRunID(rawValue: 99)
        #expect(try await fixture.refusal(of: FlowBatch(runs: [progress(missing, readThrough: 1)])) == "unknownRun")
        let look = try progress(missing, readThrough: 1, latestLook: 1)
        #expect(try await fixture.refusal(of: FlowBatch(runs: [look])) == "unknownRun")
        let exact = try progress(fixture.exact, readThrough: 1, latestLook: 1)
        #expect(try await fixture.refusal(of: FlowBatch(runs: [exact])) == "lookWithExactTimes")
        #expect(try await fixture.refusal(of: FlowBatch(runs: [progress(fixture.exact, readThrough: 1)])) == nil)
    }

    @Test func `a gap met again keeps its later end, and each reason is a gap of its own`() async throws {
        let fixture = try await FlowStoreFixture.make()
        func gap(to: Double, _ reason: GapReason, _ stream: FlowStream = .connections) throws -> FlowGap {
            let gap = try #require(ObservationGap(from: Made.time(10), to: Made.time(to), reason: reason))
            return try FlowGap(source: .sampling, stream: stream, gap: gap)
        }
        for end in [20.0, 30, 25] {
            try await fixture.store.write(FlowBatch(gaps: [gap(to: end, .fellBehind)]))
        }
        let others = try [gap(to: 12, .switchedOff), gap(to: 13, .fellBehind, .processes)]
        try await fixture.store.write(FlowBatch(gaps: others))
        let observation = try await fixture.store.observation(over: Made.time(0) ..< Made.time(60))
        #expect(try Set(observation.gaps) == Set((others + [gap(to: 30, .fellBehind)]).map(FlowGapRecord.init)))
        let after = try await fixture.store.observation(over: Made.time(30) ..< Made.time(60))
        #expect(after.gaps.isEmpty)
    }

    @Test func `a minute read twice keeps its latest reading, longest interval and highest counts`() async throws {
        let fixture = try await FlowStoreFixture.make()
        func reading(
            _ unreadable: FlowFact<UInt32>,
            max highest: UInt32?,
            _ state: CoverageState,
            every milliseconds: Int = 5000
        ) throws -> CoverageReading {
            try CoverageReading(
                run: fixture.looks,
                minute: Made.minute,
                interval: .milliseconds(milliseconds),
                state: state,
                unreadable: CountReading(latest: unreadable, maximum: highest),
                overLimit: CountReading(latest: .unknown(.notReported), maximum: nil),
                processesOverLimit: .unknown(.notCovered)
            )
        }
        let none = FlowFact<UInt32>.unknown(.notReported)
        let steps: [(CoverageReading, CoverageReading)] = try [
            (reading(none, max: nil, .overdue, every: 2500), reading(none, max: nil, .overdue, every: 2500)),
            (reading(.known(5), max: 9, .looking), reading(.known(5), max: 9, .looking)),
            (reading(.known(3), max: 4, .looking, every: 1000), reading(.known(3), max: 9, .looking)),
            (reading(none, max: nil, .switchedOff, every: 2500), reading(none, max: 9, .switchedOff)),
            (reading(.known(.max), max: .max, .looking), reading(.known(.max), max: .max, .looking)),
        ]
        for (step, (written, expected)) in steps.enumerated() {
            try await fixture.store.write(FlowBatch(coverage: [written]))
            let observation = try await fixture.store.observation(over: Made.time(0) ..< Made.time(60))
            #expect(observation.coverage == [expected], "step \(step)")
            #expect(observation.unreadable == 0)
        }
    }

    @Test func `coverage of a run the store does not have is refused`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let none = try CountReading(latest: .known(0), maximum: 0)
        let reading = try CoverageReading(
            run: FlowRunID(rawValue: 99),
            minute: Made.minute,
            interval: nil,
            state: .looking,
            unreadable: none,
            overLimit: none,
            processesOverLimit: .known(0)
        )
        #expect(try await fixture.refusal(of: FlowBatch(coverage: [reading])) == "unknownRun")
    }

    @Test func `an empty batch writes nothing`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let before = try await fixture.contents()
        try await fixture.store.write(FlowBatch())
        #expect(try await fixture.contents() == before)
    }
}
