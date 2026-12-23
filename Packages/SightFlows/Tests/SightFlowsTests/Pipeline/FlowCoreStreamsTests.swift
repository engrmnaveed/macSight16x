// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
@testable import SightFlows
import SightNet
import Testing

/// The providers' streams: openings, resyncs, streams that end, and what the last run of Sight left (store.md §15.9).
struct FlowCoreStreamsTests {
    private static let process = MadeProcess(pid: 10)

    private static func bench(_ sources: [ProviderCapabilities] = [.sampling]) -> CoreBench {
        var bench = CoreBench(sources)
        bench.add(process)
        bench.tick()
        return bench
    }

    private static func gap(_ from: Double, _ end: Double, _ reason: GapReason = .subscriberFellBehind) throws
        -> ObservationGap
    {
        try #require(ObservationGap(from: CoreBench.streamTime(from), to: CoreBench.streamTime(end), reason: reason))
    }

    private static func stored(_ from: Double, _ end: Double, _ reason: GapReason) throws -> FlowGap {
        let gap = try #require(ObservationGap(from: Fixture.time(from), to: Fixture.time(end), reason: reason))
        return try FlowGap(source: .sampling, stream: .connections, gap: gap)
    }

    // MARK: - The opening

    @Test func `the store is asked in the order that keeps the promises`() {
        var bench = Self.bench()
        bench.subscribe(.sampling, [MadeFlow(1, Self.process).record()])
        bench.pass(1)
        bench.commit()
        #expect(bench.sink.steps == ["scrub", "readLeftovers", "openRun", "write"])
        #expect(bench.sink.browsers == MadeProcess.browsers.actorKeys)
    }

    /// The times of a run are the stream's, moved by one difference.
    @Test func `a run is opened with its difference, and every time is in store time`() throws {
        var bench = Self.bench()
        bench.pass(10)
        let flow = MadeFlow(1, Self.process, at: 3)
        bench.subscribe(.sampling, [flow.record(lastSeen: 9)])
        bench.pass(1)
        bench.commit()
        let run = try #require(bench.sink.runs.values.first)
        #expect(run.streamOffset == CoreBench.offset)
        #expect(run.started == Fixture.time(10))
        let row = try #require(bench.row(flow))
        #expect(row.facts.firstSeen == Fixture.time(3))
        #expect(row.facts.lastSeen == Fixture.time(9))
        #expect(bench.readThrough() == 10)
    }

    @Test func `nothing is read while the store has no run for it`() {
        var bench = Self.bench()
        bench.storeAnswers = false
        bench.subscribe()
        #expect(bench.core.lanes[.sampling]?.phase == .awaitingRun)
        #expect(!bench.core.canRead(.sampling))
        bench.answerStore()
        #expect(bench.core.canRead(.sampling))
    }

    @Test func `a run the store refuses is given up, and the others go on`() {
        var bench = Self.bench([.sampling, .contentFilter(watchOnly: true)])
        bench.sink.failures = [.refused]
        bench.subscribe(.sampling)
        #expect(bench.core.isGivenUp(.sampling))
        #expect(!bench.core.canRead(.sampling))
        bench.subscribe(.contentFilter)
        #expect(bench.core.canRead(.contentFilter))
    }

    // MARK: - A resync

    @Test func `a resync ends inside its gap what it left out, and keeps what it restated`() throws {
        var bench = Self.bench()
        let flows = (1 ... 4).map { MadeFlow($0, Self.process) }
        bench.subscribe(.sampling, flows.prefix(3).map { $0.record() })
        bench.pass(1)
        bench.look()
        bench.pass(9)
        try bench.send(.gap(Self.gap(1, 10)))
        bench.send(.appeared(flows[0].record(lastSeen: 10)))
        bench.send(.ended(flows[1].record(lastSeen: 5, end: 8)))
        bench.send(.appeared(flows[3].record(lastSeen: 10)))
        #expect(bench.core.queue.items.contains { $0.connection == flows[3].id } == false, "nothing before the marker")
        bench.look()
        bench.send(.resynchronized)
        bench.pass(1)
        bench.commit()
        #expect(bench.row(flows[0])?.isOpen == true)
        #expect(bench.row(flows[1])?.facts.end?.time == Fixture.time(8))
        let left = try #require(bench.row(flows[2])?.end)
        #expect(left.end.time == Fixture.time(10))
        #expect(left.end.isInsideGap)
        #expect(left.lastSeen == Fixture.time(1))
        #expect(bench.row(flows[3])?.isOpen == true)
        #expect(try bench.sink.batches.flatMap(\.gaps) == [Self.stored(1, 10, .subscriberFellBehind)])
        #expect(bench.readThrough() == 10)
        #expect(bench.sink.refusals.isEmpty)
    }

    @Test func `falling behind again before the marker starts the resync over, with a gap from the first`() throws {
        var bench = Self.bench()
        let flows = (1 ... 2).map { MadeFlow($0, Self.process) }
        bench.subscribe(.sampling, flows.map { $0.record() })
        bench.pass(1)
        try bench.send(.gap(Self.gap(0, 1)))
        bench.send(.appeared(flows[0].record(lastSeen: 1)))
        bench.pass(4)
        try bench.send(.gap(Self.gap(1, 5)))
        bench.send(.appeared(flows[1].record(lastSeen: 5)))
        bench.look()
        bench.send(.resynchronized)
        bench.commit()
        #expect(bench.row(flows[0])?.end?.end.time == Fixture.time(5))
        #expect(bench.row(flows[1])?.isOpen == true)
        #expect(try bench.sink.batches.flatMap(\.gaps) == [Self.stored(0, 5, .subscriberFellBehind)])
    }

    /// It is held, so nothing of it is stored yet. Its row then says both at once.
    @Test func `a held connection that a resync leaves out is stored as ended inside the first gap`() throws {
        var bench = CoreBench()
        let process = MadeProcess(pid: 11, knownAt: nil)
        bench.add(process)
        bench.tick()
        let flow = MadeFlow(1, process)
        bench.subscribe(.sampling, [flow.record()])
        bench.pass(1)
        try bench.send(.gap(Self.gap(0, 1)))
        bench.look()
        bench.send(.resynchronized)
        bench.pass(1)
        try bench.send(.gap(Self.gap(1, 2)))
        bench.look()
        bench.send(.resynchronized)
        #expect(bench.core.waiting.count == 1)
        bench.pass(20)
        bench.commit()
        #expect(bench.row(flow)?.end?.end.time == Fixture.time(1))
        #expect(bench.core.open.count(of: .sampling) == 0)
    }

    @Test func `a provider's own gap is stored and ends nothing`() throws {
        var bench = Self.bench()
        let flow = MadeFlow(1, Self.process)
        bench.subscribe(.sampling, [flow.record()])
        bench.pass(20)
        try bench.look(.gap(Self.gap(0, 20, .fellBehind)))
        bench.commit()
        #expect(bench.row(flow)?.isOpen == true)
        #expect(try bench.sink.batches.flatMap(\.gaps) == [Self.stored(0, 20, .fellBehind)])
    }

    // MARK: - A stream that ends

    @Test func `an opening after a stream that ended is the same run with a gap`() throws {
        var bench = Self.bench()
        let flows = (1 ... 2).map { MadeFlow($0, Self.process) }
        bench.subscribe(.sampling, flows.map { $0.record() })
        bench.pass(5)
        bench.look()
        bench.core.streamEnded(.sampling)
        bench.pass(3)
        bench.subscribe(.sampling, [flows[0].record(lastSeen: 8)])
        bench.commit()
        #expect(bench.sink.runs.count == 1)
        #expect(bench.row(flows[0])?.isOpen == true)
        #expect(bench.row(flows[1])?.end?.end.time == Fixture.time(8))
        #expect(try bench.sink.batches.flatMap(\.gaps) == [Self.stored(5, 8, .notRunning)])
    }

    /// The stream ended while the store was still opening the run: the run has seen nothing, and the next opening is
    /// applied to it.
    @Test func `a stream that ends before its run is open loses nothing`() {
        var bench = Self.bench()
        let flow = MadeFlow(1, Self.process)
        bench.storeAnswers = false
        bench.subscribe(.sampling, [flow.record()])
        bench.core.streamEnded(.sampling)
        bench.answerStore()
        #expect(bench.core.lanes[.sampling]?.phase == .notSubscribed)
        bench.pass(1)
        bench.subscribe(.sampling, [flow.record(lastSeen: 1)])
        bench.pass(1)
        bench.commit()
        #expect(bench.sink.runs.count == 1)
        #expect(bench.row(flow)?.isOpen == true)
        #expect(bench.sink.refusals.isEmpty)
    }

    /// The same, with the next opening already whole when the store answers for the first.
    @Test func `a run that opens late takes the opening that is there by then`() {
        var bench = Self.bench()
        let flow = MadeFlow(1, Self.process)
        bench.storeAnswers = false
        bench.subscribe()
        bench.core.streamEnded(.sampling)
        bench.pass(2)
        bench.subscribe(.sampling, [flow.record(lastSeen: 2)])
        #expect(bench.core.lanes[.sampling]?.phase == .awaitingRun)
        bench.answerStore()
        bench.pass(1)
        bench.commit()
        #expect(bench.sink.runs.count == 1)
        #expect(bench.row(flow)?.isOpen == true)
        #expect(bench.readThrough() == 2)
    }

    // MARK: - Room

    /// An opening larger than the queue is applied as the store takes it, and nothing more is read meanwhile.
    @Test func `an opening that does not fit waits for the store, and the provider with it`() {
        var bench = CoreBench(limits: FlowLimits(held: 50, queue: 100, batch: 20))
        let process = MadeProcess(pid: 10, knownAt: nil)
        bench.add(process)
        bench.tick()
        bench.storeAnswers = false
        let flows = (1 ... 300).map { MadeFlow($0, process) }
        bench.subscribe(.sampling, flows.map { $0.record() })
        #expect(!bench.core.canRead(.sampling))
        bench.answerStore()
        #expect(bench.core.waiting.count == 50)
        #expect(!bench.core.canRead(.sampling))
        // Nothing is ever known of the process, so each fifty wait their fifteen seconds; none loses its place to
        // another.
        bench.pass(89)
        #expect(!bench.core.canRead(.sampling))
        #expect(bench.readThrough() == 0)
        bench.pass(1)
        bench.commit()
        #expect(bench.core.canRead(.sampling))
        #expect(bench.sink.rows.count == 300)
        #expect(bench.core.counts.farEndsNotKept.timeLimit == 300)
        #expect(bench.core.counts.farEndsNotKept.roomLimit == 0)
        #expect(bench.sink.refusals.isEmpty)
    }

    @Test func `a stream is not read while the queue has no room for another connection`() {
        var bench = CoreBench(limits: FlowLimits(queue: 10, batch: 100))
        bench.add(Self.process)
        bench.tick()
        bench.subscribe()
        for number in 1 ... 5 {
            #expect(bench.core.canRead(.sampling))
            bench.send(.appeared(MadeFlow(number, Self.process).record()))
        }
        #expect(!bench.core.canRead(.sampling))
        bench.pass(1)
        #expect(bench.core.queue.items.count == 5)
        #expect(bench.core.canRead(.sampling))
    }

    // MARK: - What breaks the contract

    @Test func `records out of place are left out and counted, and change nothing`() {
        var bench = Self.bench()
        let flow = MadeFlow(1, Self.process)
        bench.subscribe(.sampling, [flow.record()])
        bench.pass(1)
        let strangers: [ConnectionEvent] = [
            .updated(MadeFlow(2, Self.process).record()),
            .ended(MadeFlow(3, Self.process).record(end: 1)),
            .updated(MadeFlow(1, MadeProcess(pid: 11)).record(lastSeen: 1)),
            .appeared(MadeFlow(4, Self.process, source: .contentFilter).record()),
            .resynchronized,
        ]
        for event in strangers {
            bench.send(event)
        }
        #expect(bench.core.counts.recordsRefused == strangers.count)
        bench.commit()
        #expect(bench.sink.rows.keys.map(\.self) == [flow.id])
        #expect(bench.row(flow)?.attribution.process?.key == Self.process.key)
    }

    @Test func `no more connections are handed over than a provider may have open`() {
        var bench = CoreBench()
        bench.add(Self.process)
        bench.tick()
        let limit = ProviderStream.openRecordLimit
        bench.subscribe(.sampling, (1 ... limit).map { MadeFlow($0, Self.process).record() })
        // The held are at most half of them, so the opening is applied in parts.
        bench.pass(60)
        #expect(bench.core.open.count(of: .sampling) == limit)
        bench.send(.appeared(MadeFlow(limit + 1, Self.process, at: 60).record()))
        bench.pass(1)
        #expect(bench.core.open.count(of: .sampling) == limit)
        #expect(bench.core.counts.recordsRefused == 1)
    }
}
