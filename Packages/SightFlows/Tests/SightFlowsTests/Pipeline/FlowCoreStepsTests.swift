// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
@testable import SightFlows
import SightNet
import Testing

/// What the store is asked, and when: commits, a store that fails or refuses, coverage, and what the last run of Sight
/// left (store.md §15.9).
struct FlowCoreStepsTests {
    private static let process = MadeProcess(pid: 10)

    private static func bench(
        _ sources: [ProviderCapabilities] = [.sampling],
        limits: FlowLimits = FlowLimits()
    ) -> CoreBench {
        var bench = CoreBench(sources, limits: limits)
        bench.add(process)
        bench.tick()
        bench.subscribe()
        bench.subscribeToSessions()
        return bench
    }

    // MARK: - Commits

    @Test func `what waits is written every fifteen seconds`() {
        var bench = Self.bench()
        let flow = MadeFlow(1, Self.process)
        bench.look(.appeared(flow.record()))
        bench.pass(14.999)
        #expect(bench.row(flow) == nil)
        bench.pass(0.001)
        #expect(bench.row(flow) != nil)
        #expect(bench.sink.batches.count == 1)
    }

    @Test func `or as soon as there is a full batch of it, which then says nothing of how far a run was read`() {
        var bench = Self.bench(limits: FlowLimits(batch: 3))
        bench.pass(1)
        for number in 1 ... 5 {
            bench.send(.appeared(MadeFlow(number, Self.process, at: 1).record()))
        }
        bench.look()
        bench.pass(0.4)
        #expect(bench.sink.batches.map(\.changes.count) == [3])
        #expect(bench.sink.batches.map(\.runs.count) == [0])
        #expect(bench.core.queue.items.count == 2)
        #expect(bench.readThrough() == 0)
        bench.commit()
        #expect(bench.sink.batches.map(\.changes.count) == [3, 2])
        #expect(bench.readThrough() == 1)
    }

    /// Looks alone are no news: how far a run was read is written once a minute.
    @Test func `an idle run is written once a minute`() {
        var bench = Self.bench()
        for _ in 0 ..< 60 {
            bench.pass(5)
            bench.look()
        }
        // At 15 s, and then as each minute begins.
        #expect(bench.sink.batches.count == 6)
        #expect(bench.sink.batches.allSatisfy { $0.changes.isEmpty && $0.runs.count == 1 })
        #expect(bench.readThrough() == 295)
    }

    // MARK: - A store that fails

    /// A full disk: nothing leaves the queue, it is tried again at the next interval, and nothing is written twice.
    @Test func `a write that fails is tried again with all it had`() {
        var bench = Self.bench()
        let flows = (1 ... 2).map { MadeFlow($0, Self.process) }
        bench.look(.appeared(flows[0].record()))
        bench.sink.failures = [.writeFailed]
        bench.pass(15)
        #expect(bench.core.counts.writesFailed == 1)
        #expect(bench.core.queue.items.count == 1)
        bench.send(.appeared(flows[1].record()))
        bench.pass(14.999)
        #expect(bench.sink.rows.isEmpty)
        bench.pass(0.001)
        #expect(bench.sink.rows.count == 2)
        #expect(bench.core.counts.writesFailed == 1)
        #expect(bench.core.queue.items.isEmpty)
    }

    /// Each with the seconds until it is.
    @Test(arguments: [("scrub", 60.0), ("readLeftovers", 15), ("openRun", 15)])
    func `every other step that fails is tried again too, before anything after it`(step: String, wait: Double) {
        var bench = CoreBench()
        bench.add(Self.process)
        let earlier = ["scrub", "readLeftovers", "openRun"].prefix { $0 != step }
        bench.sink.failures = earlier.map { _ in nil } + [.notOpen]
        bench.tick()
        bench.subscribe(.sampling, [MadeFlow(1, Self.process).record()])
        #expect(bench.sink.steps == earlier + [step])
        bench.pass(wait - 0.001)
        #expect(bench.sink.steps == earlier + [step])
        bench.pass(1.001)
        bench.commit()
        #expect(bench.sink.steps.filter { $0 == step }.count == 2)
        #expect(bench.sink.rows.count == 1)
    }

    /// A store that is slow: the reading stops at the queue's bound, nothing is dropped, and all of it is written when
    /// the store is back.
    @Test func `while the store does not answer the queue fills, reading stops, and nothing is lost`() {
        var bench = Self.bench(limits: FlowLimits(held: 20, queue: 60, batch: 25))
        bench.look(.appeared(MadeFlow(1, Self.process).record()))
        bench.pass(1)
        bench.storeAnswers = false
        bench.commit()
        var sent = 1
        while sent < 200, bench.core.canRead(.sampling) {
            sent += 1
            bench.send(.appeared(MadeFlow(sent, Self.process).record()))
            bench.pass(0.5)
        }
        // Every connection needs two places while it is held, so the last place stays free.
        #expect(sent == 59)
        #expect(bench.core.queue.items.count == 59)
        bench.pass(300)
        #expect(bench.core.queue.items.count == 59)
        bench.answerStore()
        bench.commit()
        #expect(bench.sink.rows.count == sent)
        #expect(bench.core.canRead(.sampling))
    }

    // MARK: - A store that refuses

    /// The one item the store will not take is found by halves, left out and counted; all others are written.
    @Test func `a batch that is refused loses only the change that is refused`() throws {
        var bench = Self.bench()
        let flows = (1 ... 9).map { MadeFlow($0, Self.process) }
        for flow in flows {
            bench.send(.appeared(flow.record()))
        }
        bench.look()
        bench.pass(1)
        // The store has this one already, which the pipeline cannot know.
        let double = try #require(bench.core.queue.items.first { $0.connection == flows[5].id })
        #expect(bench.sink.take(.write(FlowBatch([double], coverage: [], runs: []))).isDone)
        bench.pass(0.5)
        bench.look(.ended(flows[5].record(lastSeen: 1, end: 1.5)))
        bench.commit()
        #expect(bench.sink.rows.count == 9)
        #expect(bench.core.counts.changesRefused == 1)
        // Its end went with its first record: the pipeline holds it to be unknown to the store.
        #expect(bench.row(flows[5])?.isOpen == true)
        #expect(bench.core.queue.items.isEmpty)
        #expect(bench.readThrough() == 1.5)
    }

    @Test func `what is said of the runs is refused alone, and the rest is written`() {
        var bench = Self.bench()
        bench.look(.appeared(MadeFlow(1, Self.process).record()))
        bench.pass(1)
        bench.sink.failures = [.refused, nil, .refused]
        bench.commit()
        #expect(bench.sink.rows.count == 1)
        #expect(bench.sink.batches.map(\.runs.count) == [0])
        #expect(bench.core.counts.changesRefused == 1)
        bench.pass(60)
        #expect(bench.sink.batches.last?.runs.count == 1)
    }

    // MARK: - Coverage

    @Test func `each minute of a run gets its reading, the latest of it with the greatest count`() throws {
        var bench = Self.bench([.sampling])
        bench.capabilities[.sampling]?.unreadableProcesses = .known(4)
        bench.pass(15)
        bench.capabilities[.sampling]?.unreadableProcesses = .known(2)
        bench.status = FlowSourceStatus(
            state: .overdue, processesOverLimit: .known(7), watchLimited: nil, lookLimited: nil
        )
        bench.pass(45)
        bench.commit()
        let readings = bench.sink.coverage.values.sorted { $0.minute < $1.minute }
        // The run starts on a whole minute.
        #expect(readings.map(\.minute) == [0, 60].map { FlowCore.minute(of: Fixture.time(0)) + $0 })
        let first = try #require(readings.first)
        #expect(try first.unreadable == CountReading(latest: .known(2), maximum: 4))
        #expect(first.state == .overdue)
        #expect(first.processesOverLimit == .known(7))
        #expect(first.interval == .seconds(5))
        #expect(bench.core.lanes[.sampling]?.coverage.isEmpty == true)
    }

    /// Someone watches for a part of a minute, and Sight looks each second then. What could be missed in the rest of
    /// the minute is what five seconds let by, whether or not the store has taken a reading of it before.
    @Test(arguments: [true, false], [([5, 1, 1], 5), ([1, 5, 1], 5), ([1, 1, 5], 5), ([1, 1, 1], 1)])
    func `a minute has the longest interval that was in force in it`(
        storeAnswers: Bool,
        minute: (intervals: [Int], longest: Int)
    ) {
        var sampling = ProviderCapabilities.sampling
        sampling.interval = .seconds(minute.intervals[0])
        var bench = Self.bench([sampling])
        bench.storeAnswers = storeAnswers
        for interval in minute.intervals {
            bench.capabilities[.sampling]?.interval = .seconds(interval)
            bench.pass(16)
        }
        bench.answerStore()
        bench.commit()
        let readings = bench.sink.coverage.values.map(\.interval)
        #expect(readings == [.seconds(minute.longest)])
    }

    @Test func `minutes wait for a store that does not answer, a day of them at the most`() {
        var bench = Self.bench(limits: FlowLimits(coverageMinutes: 3))
        bench.storeAnswers = false
        bench.commit()
        bench.pass(600)
        #expect(bench.core.lanes[.sampling]?.coverage.count == 3)
        bench.answerStore()
        bench.commit()
        #expect(bench.core.lanes[.sampling]?.coverage.isEmpty == true)
    }

    // MARK: - What the last run of Sight left

    /// A crash with connections held and queued: the gap of the next start begins at what the store was told was read,
    /// which is before all of them.
    @Test func `a crash while connections are held is covered by the next start's gap`() throws {
        var slow = MadeProcess(pid: 11)
        slow.knownAt = nil
        var bench = Self.bench()
        bench.add(slow)
        let stored = MadeFlow(1, Self.process, at: 10)
        bench.pass(10)
        bench.look(.appeared(stored.record()))
        bench.pass(5)
        bench.look()
        let held = MadeFlow(2, slow, at: 20)
        bench.pass(5)
        bench.look(.appeared(held.record()))
        bench.pass(4)
        bench.look()
        bench.commit()
        #expect(bench.row(held) == nil)
        #expect(bench.readThrough() == 15)

        bench.crash(for: 36)
        bench.tick()
        bench.subscribe(.sampling, [MadeFlow(3, Self.process, at: 60).record()])
        bench.commit()
        let gaps = bench.sink.batches.flatMap(\.gaps)
        #expect(gaps.map(\.stream) == [.connections, .processes])
        #expect(gaps.map(\.gap) == Array(repeating: ObservationGap(
            from: Fixture.time(15), to: Fixture.time(60), reason: .notRunning
        ), count: 2))
        let end = try #require(bench.row(stored)?.end)
        #expect(end.end.time == Fixture.time(60))
        #expect(end.lastSeen == Fixture.time(15))
        let first = try #require(bench.sink.progress[FlowRunID(rawValue: 1)])
        #expect(first.ended == Fixture.time(15))
        #expect(bench.sink.runs.count == 2)
        #expect(bench.sink.refusals.isEmpty)
    }

    /// A provider that is no longer read, as the sampling one once the filter takes over, has no opening that would end
    /// its run.
    @Test func `a run of a provider that is no longer read is ended at the start`() {
        var bench = Self.bench()
        let flow = MadeFlow(1, Self.process)
        bench.look(.appeared(flow.record()))
        bench.pass(15)
        var next = CoreBench([.contentFilter(watchOnly: true)], sink: bench.sink, at: 30)
        next.pass(15)
        #expect(next.row(flow)?.end?.end.time == Fixture.time(30))
        #expect(next.sink.progress[FlowRunID(rawValue: 1)]?.ended == Fixture.time(0))
        #expect(next.sink.batches.last?.gaps.map(\.stream) == [.connections, .processes])
    }

    /// The store's own clock was set back between two starts: the gap has no length, and nothing goes backwards.
    @Test func `a start earlier than the last run's reading makes a gap with no length`() {
        var bench = Self.bench()
        bench.pass(100)
        bench.look(.appeared(MadeFlow(1, Self.process, at: 100).record()))
        bench.pass(1)
        bench.commit()
        bench.crash(for: -50)
        bench.tick()
        bench.subscribe()
        bench.commit()
        #expect(bench.sink.batches.last?.gaps.first?.gap == ObservationGap(
            from: Fixture.time(100), to: Fixture.time(100), reason: .notRunning
        ))
        #expect(bench.sink.refusals.isEmpty)
    }
}

private extension FlowStepResult {
    var isDone: Bool {
        switch self {
        case .done: true
        default: false
        }
    }
}
