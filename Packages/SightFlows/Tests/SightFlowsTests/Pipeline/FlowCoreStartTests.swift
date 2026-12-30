// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
@testable import SightFlows
import SightNet
import Testing

/// The time between the last run of Sight and the first look of this one: until Sight started it was not running, and
/// from then on it was not looking yet (store.md §15.9).
struct FlowCoreStartTests {
    private static let process = MadeProcess(pid: 10)

    /// A gap's two times, in seconds, and its reason.
    struct Gap: Sendable {
        let from: Double
        let to: Double
        let reason: GapReason

        init(_ from: Double, _ to: Double, _ reason: GapReason) {
            (self.from, self.to, self.reason) = (from, to, reason)
        }
    }

    /// How a start goes: how long after the last run's crash Sight starts, how long it then takes to look, and the gaps
    /// that tell of it. The last run was read until 100.
    struct Start: Sendable, CustomTestStringConvertible {
        let away: Double
        let opening: Double
        let gaps: [Gap]

        init(_ away: Double, opening: Double, _ gaps: Gap...) {
            (self.away, self.opening, self.gaps) = (away, opening, gaps)
        }

        var testDescription: String {
            "started \(away) seconds later, looked \(opening) seconds after that"
        }
    }

    static let starts = [
        // The store's files are rebuilt.
        Start(3600, opening: 240, Gap(100, 3700, .notRunning), Gap(3700, 3940, .notLooking)),
        // An ordinary start, which looks within the time that Sight may go without a look.
        Start(3600, opening: 0, Gap(100, 3700, .notRunning)),
        Start(3600, opening: 1.5, Gap(100, 3701.5, .notRunning)),
        Start(3600, opening: 5, Gap(100, 3705, .notRunning)),
        Start(3600, opening: 5.25, Gap(100, 3700, .notRunning), Gap(3700, 3705.25, .notLooking)),
        // Read until then by the same start, and the store's own clock set back between the two: nothing goes
        // backwards, and a gap of no length is told of only where there is no other.
        Start(0, opening: 240, Gap(100, 340, .notLooking)),
        Start(-50, opening: 240, Gap(100, 290, .notLooking)),
        Start(-50, opening: 30, Gap(100, 100, .notRunning)),
    ]

    /// What the last run left open ended somewhere in the whole time, and nobody knows in which part.
    @Test(arguments: starts)
    func `until it started Sight was not running, and then not looking`(_ start: Start) throws {
        var bench = Self.crashed()
        bench.crash(for: start.away, opening: start.opening)
        bench.tick()
        bench.subscribe()
        bench.commit()
        for stream in FlowStream.allCases {
            let gaps = bench.sink.batches.flatMap(\.gaps).filter { $0.stream == stream }.map(\.gap)
            let expected = start.gaps.map {
                ObservationGap(from: Fixture.time($0.from), to: Fixture.time($0.to), reason: $0.reason)
            }
            #expect(gaps == expected)
        }
        let end = try #require(bench.row(MadeFlow(1, Self.process))?.end)
        #expect(end.end.time == Fixture.time(max(100, 100 + start.away + start.opening)))
        #expect(end.lastSeen == Fixture.time(100))
        #expect(bench.sink.refusals.isEmpty)
    }

    /// With each provider whose run is ended there are two, and one that is no longer read is ended the same.
    @Test func `every provider that the last run read has its own`() {
        var bench = Self.crashed([.sampling, .contentFilter(watchOnly: true)])
        var next = CoreBench([.contentFilter(watchOnly: true)], sink: bench.sink, appStarted: 200, at: 300)
        next.tick()
        next.subscribe(.contentFilter)
        next.commit()
        bench = next
        for source in [ConnectionProviderID.sampling, .contentFilter] {
            let gaps = bench.sink.batches.flatMap(\.gaps).filter { $0.source == source && $0.stream == .connections }
            #expect(gaps.map(\.gap.reason) == [.notRunning, .notLooking], "\(source)")
            #expect(gaps.map(\.gap.to) == [Fixture.time(200), Fixture.time(300)], "\(source)")
        }
    }

    /// Nothing was seen before, so there is nothing that a gap could be told of.
    @Test func `the first start ever has no gap, however long it takes`() {
        var bench = CoreBench(appStarted: 0, at: 600)
        bench.add(Self.process)
        bench.tick()
        bench.subscribe()
        bench.commit()
        #expect(bench.sink.batches.flatMap(\.gaps).isEmpty)
        #expect(bench.sink.runs.count == 1)
    }

    /// The app makes its pipeline with a clock that has the moment, and has no other way to say it.
    @Test func `the pipeline goes by the moment that its clock was given`() async {
        let clock = RigClock()
        let sessions = RigSessions(clock)
        let streamTime = { @Sendable in CoreBench.streamTime(300) }
        let pipeline = FlowPipeline(
            sources: [FlowSource(id: .sampling, provider: RigProvider(.sampling, clock), streamTime: streamTime) {
                FlowSourceStatus(state: .looking, processesOverLimit: .known(0), watchLimited: nil, lookLimited: nil)
            }],
            sessions: FlowSessionFeed(
                id: .sampling, sessions: sessions, processes: sessions, streamTime: streamTime
            ),
            sink: RigSink(),
            clock: FlowClock(
                appStarted: Fixture.time(200),
                elapsed: { .seconds(300) },
                storeTime: { Fixture.time(300) },
                sleep: { _ in }
            ),
            personUserID: 501,
            browsers: MadeProcess.browsers,
            agents: .none
        )
        #expect(await pipeline.core.appStarted == Fixture.time(200))
    }

    /// A run that is open and has a connection, read until 100, when Sight crashes.
    private static func crashed(_ sources: [ProviderCapabilities] = [.sampling]) -> CoreBench {
        var bench = CoreBench(sources)
        bench.add(process)
        bench.tick()
        for source in sources {
            bench.subscribe(source.provider)
        }
        bench.subscribeToSessions()
        bench.look(.appeared(MadeFlow(1, process).record()))
        bench.pass(100)
        bench.look()
        bench.commit()
        return bench
    }
}
