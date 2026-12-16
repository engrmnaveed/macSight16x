// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightFlows
import SightNet
import Testing

/// What describes a run, its progress, its gaps and a minute of its coverage: each refuses what the tables refuse.
@Suite("Runs, gaps and coverage")
struct FlowRunTests {
    let run = FlowRunID(rawValue: 7)

    @Test func `a gap's times are finite numbers`() throws {
        let gap = try #require(ObservationGap(
            from: Date(timeIntervalSince1970: -.infinity),
            to: Fixture.time(1),
            reason: .notRunning
        ))
        #expect(Fixture.refuses(.timeNotFinite) { () throws(FlowValueRefusal) in
            try FlowGap(source: .sampling, stream: .connections, gap: gap)
        })
        let finite = try #require(ObservationGap(from: Fixture.time(0), to: Fixture.time(1), reason: .notRunning))
        _ = try FlowGap(source: .sampling, stream: .connections, gap: finite)
    }

    @Test func `a run's times are never before it started`() throws {
        let flowRun = try runValue()
        _ = try FlowRunProgress(
            run: run,
            of: flowRun,
            readThrough: Fixture.time(0),
            latestLook: Fixture.time(0),
            ended: Fixture.time(0)
        )
        #expect(Fixture.refuses(.beforeRunStarted) { () throws(FlowValueRefusal) in
            try FlowRunProgress(run: run, of: flowRun, readThrough: Fixture.time(-1), latestLook: nil, ended: nil)
        })
        #expect(Fixture.refuses(.beforeRunStarted) { () throws(FlowValueRefusal) in
            try FlowRunProgress(
                run: run,
                of: flowRun,
                readThrough: Fixture.time(5),
                latestLook: Fixture.time(-0.5),
                ended: nil
            )
        })
        #expect(Fixture.refuses(.beforeRunStarted) { () throws(FlowValueRefusal) in
            try FlowRunProgress(
                run: run,
                of: flowRun,
                readThrough: Fixture.time(5),
                latestLook: nil,
                ended: Fixture.time(-9)
            )
        })
        let ahead = try FlowRunProgress(
            run: run,
            of: flowRun,
            readThrough: Fixture.time(5),
            latestLook: Fixture.time(6),
            ended: nil
        )
        #expect(ahead.latestLook == Fixture.time(6), "a look may be reported before its events are read")
    }

    @Test func `a run takes its table from the provider's capabilities`() throws {
        let capabilities = ProviderCapabilities.sampling
        let flowRun = try FlowRun(
            capabilities: capabilities,
            started: Fixture.time(0),
            streamOffset: 3.25,
            offsetSettled: false
        )
        #expect(flowRun.source == .sampling)
        #expect(flowRun.coverage == capabilities.coverage)
        #expect(flowRun.scope == capabilities.scope)
        #expect(flowRun.nameSources == capabilities.nameSources)
        #expect(flowRun.canEnforce == capabilities.canEnforce)
        #expect(Fixture.refuses(.timeNotFinite) { () throws(FlowValueRefusal) in
            try FlowRun(capabilities: capabilities, started: Fixture.time(0), streamOffset: .nan, offsetSettled: true)
        })
    }

    @Test func `a count's maximum is never below its latest value`() throws {
        _ = try CountReading(latest: .known(3), maximum: 7)
        _ = try CountReading(latest: .known(3), maximum: 3)
        _ = try CountReading(latest: .unknown(.notReported), maximum: 2)
        _ = try CountReading(latest: .unknown(.notReported), maximum: nil)
        #expect(Fixture.refuses(.maximumBelowLatest) { () throws(FlowValueRefusal) in
            try CountReading(latest: .known(3), maximum: 2)
        })
        #expect(Fixture.refuses(.maximumBelowLatest) { () throws(FlowValueRefusal) in
            try CountReading(latest: .known(3), maximum: nil)
        })
    }

    @Test func `a minute's coverage has an interval of at least a millisecond, or none`() throws {
        #expect(try reading(interval: .seconds(5)).intervalMilliseconds == 5000)
        #expect(try reading(interval: .microseconds(1500)).intervalMilliseconds == 1)
        #expect(try reading(interval: nil).intervalMilliseconds == nil)
        for interval: Duration in [.zero, .microseconds(999), .seconds(-1)] {
            #expect(Fixture.refuses(.intervalNotPositive) { () throws(FlowValueRefusal) in
                try reading(interval: interval)
            }, "\(interval) is 0 or less in whole milliseconds")
        }
    }

    @Test func `a minute is the Unix seconds of a whole minute`() throws {
        _ = try reading(minute: 1_800_000_000, interval: nil)
        _ = try reading(minute: 0, interval: nil)
        for minute: Int64 in [29_999_999, 1_800_000_030, 1_800_000_001] {
            #expect(Fixture.refuses(.notOnBoundary) { () throws(FlowValueRefusal) in
                try reading(minute: minute, interval: nil)
            }, "\(minute) is no whole minute in Unix seconds")
        }
    }

    func reading(minute: Int64 = 1_800_000_000, interval: Duration?) throws(FlowValueRefusal) -> CoverageReading {
        let counts = try CountReading(latest: .known(0), maximum: 0)
        return try CoverageReading(
            run: run,
            minute: minute,
            interval: interval,
            state: .looking,
            unreadable: counts,
            overLimit: counts,
            processesOverLimit: .known(0)
        )
    }

    func runValue() throws(FlowValueRefusal) -> FlowRun {
        try FlowRun(
            source: .sampling,
            started: Fixture.time(0),
            streamOffset: 0,
            offsetSettled: true,
            scope: .sameUser,
            coverage: ProviderCapabilities.sampling.coverage,
            nameSources: [],
            canEnforce: false
        )
    }
}
