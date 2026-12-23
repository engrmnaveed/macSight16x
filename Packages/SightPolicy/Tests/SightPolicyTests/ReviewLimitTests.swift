// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// How many items wait, in all and about one actor, and how many decided ones can come back (policy-engine §9).
@Suite("Review queue: its limits")
struct ReviewLimitTests {
    /// Adds items about apps, `count` for each of `apps`, a microsecond apart: h0 of each, then h1 of each, and so on.
    static func fill(_ bench: inout ReviewBench, apps: Range<Int>, count: Int) throws {
        for index in 0 ..< count {
            for app in apps {
                bench.flows.clock.advance(microseconds: 1)
                let left = try bench.note("h\(index).example", by: Holder.otherApp(app))
                #expect(left.isEmpty)
            }
        }
    }

    /// Four apps with a full share each fill the queue.
    static func full() throws -> ReviewBench {
        var bench = ReviewBench()
        try fill(&bench, apps: 0 ..< 4, count: ReviewQueue.mostForOneActor)
        #expect(bench.queue.items.count == ReviewQueue.mostWaiting)
        return bench
    }

    // MARK: One actor's share

    @Test func `an agent that tries a thousand hosts pushes out its own oldest items and nobody else's`() throws {
        var bench = ReviewBench()
        let others: [FlowActor] = [Holder.signedApp, Holder.session(1, agent: Fixture.otherAgent), .program]
        for other in others {
            try bench.note("a.example", by: other)
        }
        var left: [ReviewedItem] = []
        for index in 0 ..< 1000 {
            bench.flows.clock.advance(microseconds: 1)
            // From three sessions, since a share is the agent's and not a session's.
            left += try bench.note("h\(index).example", by: Holder.session(Int32(index % 3)))
        }
        #expect(ReviewQueue.mostForOneActor == 250)
        #expect(bench.queue.items.prefix(3).map(\.record.actor) == others)
        #expect(bench.queue.items.count == 253)
        let gone = left.map(\.item.record.place.destination)
        #expect(gone == (0 ..< 750).map { Fixture.named("h\($0).example") })
        #expect(left.allSatisfy { $0.outcome == .undecided })
    }

    /// One of them can start as many processes as it likes, so a process has no share of its own.
    @Test func `programs nothing names have one share between them`() throws {
        var bench = ReviewBench()
        for pid in 0 ..< Int32(300) {
            bench.flows.clock.advance(microseconds: 1)
            try bench.see(bench.flows.flow(.program, process: .known(Holder.process(pid))))
        }
        #expect(bench.queue.items.count == 250)
        #expect(bench.queue.items.first?.record.process == .known(Holder.process(50)))
    }

    // MARK: A full queue

    @Test func `in a full queue an actor new to it takes the place of the oldest item of those with the most`() throws {
        var bench = try Self.full()
        let first = try #require(bench.queue.items.first)
        // A repeat takes no place.
        let repeated = try bench.note("h1.example", by: Holder.otherApp(2))
        #expect(repeated.isEmpty)
        let left = try bench.note("a.example", by: Holder.otherApp(9))
        #expect(left == [ReviewedItem(item: first, outcome: .undecided)])
        #expect(bench.queue.items.count == 1000)
        // Its next one takes its own place, though it has two and the others hundreds.
        bench.flows.clock.advance(microseconds: 1)
        let next = try bench.note("b.example", by: Holder.otherApp(9))
        #expect(next.map(\.item.record.actor) == [Holder.otherApp(9)])
        #expect(next.map(\.item.record.place.destination) == [Fixture.named("a.example")])
        #expect(bench.queue.items.count == 1000)
    }

    @Test func `a stream of notes keeps to both limits, and every item that leaves is given back once`() throws {
        var random = TableRandom(seed: 11)
        var bench = ReviewBench()
        var left: [ReviewItemID] = []
        var flows = 0
        for _ in 0 ..< 6000 {
            bench.flows.clock.advance(microseconds: Int64(random.below(100_000_000)))
            let gone = try bench.note("h\(random.below(2000)).example", by: Holder.otherApp(random.below(6)))
            left += gone.map(\.item.id)
            flows += gone.map(\.item.flows).reduce(0, +)
            #expect(bench.queue.items.count <= ReviewQueue.mostWaiting)
        }
        #expect(bench.queue.items.count == ReviewQueue.mostWaiting)
        let shares = Dictionary(grouping: bench.queue.items, by: \.record.actor).mapValues(\.count)
        #expect(shares.values.allSatisfy { $0 <= ReviewQueue.mostForOneActor })
        #expect(!left.isEmpty)
        #expect(Set(left).count == left.count)
        #expect(Set(left).isDisjoint(with: bench.queue.items.map(\.id)))
        #expect(flows + bench.queue.items.map(\.flows).reduce(0, +) == 6000)
    }

    @Test func `a stored queue over the limits loses no item unsaid`() throws {
        var bench = try Self.full()
        // Two more about one app than its share, and one about an actor of its own, all older than the rest.
        var older = HoldBench()
        let extra = try [Holder.otherApp(3), Holder.otherApp(3), .program].enumerated().map { index, actor in
            let flow = older.flow(actor, to: Fixture.named("old\(index).example"))
            return try #require(ReviewItem(id: ReviewItemID(rawValue: Fixture.id(1 + index)), flow, decided: .note))
        }
        bench.queue = ReviewQueue(bench.queue.items + extra)
        #expect(bench.queue.items.count == 1003)
        let oldest = try #require(bench.queue.items.first { $0.record.actor == Holder.otherApp(1) })
        let left = try bench.note("h5.example", by: Holder.otherApp(1))
        // First what is over a share, and then one for the queue, from the actor whose flow came.
        #expect(left.map(\.item) == extra.prefix(2) + [oldest])
        #expect(bench.queue.items.count == ReviewQueue.mostWaiting)
    }

    // MARK: What can come back

    /// The memory of what was decided has a limit of its own, since each of 100 actions can decide a thousand items.
    @Test func `at most 1,000 decided items are kept, and the last action can always be undone`() throws {
        var undo = ReviewUndo()
        var bench = try Self.full()
        let items = bench.queue.items
        #expect(items.count == ReviewUndo.mostItems)
        for part in [items.prefix(400), items.dropFirst(400).prefix(600)] {
            undo.add(.stop, [], Array(part))
        }
        #expect(undo.keptItems == [400, 600])
        undo.add(.stop, [], [items[0]])
        #expect(undo.keptItems == [600, 1])
        undo.add(.stop, [], items)
        #expect(undo.keptItems == [1000])
        // The same through the queue: the action on one more item leaves no room for the one before.
        try bench.take(.stop)
        try bench.note("one-more.example")
        try bench.take(.stop)
        try bench.undo()
        #expect(bench.queue.items.count == 1)
        #expect(!bench.canUndo)
    }

    @Test func `an undo never leaves more than may wait, and gives back what leaves`() throws {
        var bench = try Self.full()
        let early = bench.queue.items.filter { $0.record.actor == Holder.otherApp(0) }
        try bench.take(.stop, for: early.map(\.id))
        try Self.fill(&bench, apps: 4 ..< 5, count: 250)
        #expect(bench.queue.items.count == 1000)
        let left = try bench.undo()
        #expect(bench.queue.items.count == 1000)
        #expect(left.count == 250)
        #expect(left.allSatisfy { $0.outcome == .undecided })
    }
}
