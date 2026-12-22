// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// What waits in the review queue, for how long, and how it is grouped (policy-engine §9).
@Suite("Review queue")
struct ReviewQueueTests {
    // MARK: What is queued

    @Test(arguments: ReasonCode.allCases)
    func `a stop from a setting is queued and one by the person's own command goes to history`(
        _ reason: ReasonCode
    ) throws {
        let persons: Set<ReasonCode> = [.pausedActor, .pausedAllAgents, .rule, .never]
        var bench = ReviewBench()
        let left = try bench.see(bench.flows.flow(reason: reason), .stop)
        #expect(bench.queue.items.isEmpty == persons.contains(reason))
        #expect(left.map(\.outcome) == (persons.contains(reason) ? [.personsCommand] : []))
        #expect(left.flatMap(\.item.offers).isEmpty)
    }

    @Test func `a flow that passed leaves nothing, and a hold leaves its item only when it ends`() {
        var bench = ReviewBench()
        let id = ReviewItemID(rawValue: Fixture.id(1))
        #expect(ReviewItem(id: id, bench.flows.flow(), decided: .pass) == nil)
        #expect(ReviewItem(id: id, bench.flows.flow(), decided: .hold) == nil)
    }

    /// It is shown, and never brought up (`docs/decisions.md` #62 a).
    @Test(arguments: [Verdict.note, .stop])
    func `another person's flow leaves nothing to review`(_ verdict: Verdict) {
        var bench = ReviewBench()
        let id = ReviewItemID(rawValue: Fixture.id(1))
        #expect(ReviewItem(id: id, bench.flows.flow(isOtherAccount: true), decided: verdict) == nil)
        #expect(ReviewItem(id: id, bench.flows.flow(), decided: verdict) != nil)
    }

    @Test func `a hold the person's pause ended goes straight to history`() throws {
        var bench = ReviewBench()
        try bench.flows.hold(#require(Optional(bench.flows.flow())))
        let left = bench.end(bench.flows.queue.pause(nil, at: bench.flows.clock.now))
        #expect(left.map(\.outcome) == [.personsCommand])
        #expect(bench.queue.items.isEmpty)
    }

    // MARK: Repeats

    @Test func `a repeat is counted on the item that waits and never makes it younger`() throws {
        var bench = ReviewBench()
        try bench.note("a.example")
        let first = try #require(bench.queue.items.first)
        bench.flows.clock.advance(seconds: 60)
        try bench.note("a.example")
        let hold = try bench.flows.wait(bench.flows.flow(to: Fixture.named("a.example")))
        bench.end(bench.flows.answer(hold, .keepStopped).ends)
        let item = try #require(bench.queue.items.first)
        #expect(bench.queue.items.count == 1)
        #expect(item.id == first.id)
        #expect(item.firstSeen == first.firstSeen)
        #expect(item.lastSeen == bench.flows.clock.now.wall)
        #expect(item.flows == 3)
        // It says what happened last.
        #expect(item.cause == .held(.keptStopped, wasShown: true))
        #expect(item.hold == hold)
    }

    static let apart: [FlowPair] = [
        FlowPair("another session", { $0.flow() }, { $0.flow(Holder.session(1)) }),
        FlowPair("another host", { $0.flow() }, { $0.flow(to: Fixture.named("other.example")) }),
        FlowPair("a web view and its app", { $0.flow(Holder.signedApp, isBrowser: true) }, {
            $0.flow(Holder.signedApp)
        }),
        FlowPair("somewhere not known, in another direction", { $0.flow(to: Places.nowhere) }, {
            $0.flow(to: Fixture.destination(address: nil, direction: .known(.inbound)))
        }),
        FlowPair(
            "no known process",
            { $0.flow(.program, process: .unknown(.notReported)) },
            { $0.flow(.program, process: .unknown(.notReported)) }
        ),
    ]

    @Test(arguments: apart)
    func `flows of two programs, or to two places, are two items`(_ pair: FlowPair) throws {
        var bench = ReviewBench()
        try bench.see(pair.first(&bench.flows))
        try bench.see(pair.second(&bench.flows))
        #expect(bench.queue.items.count == 2)
    }

    static let together: [FlowPair] = [
        FlowPair("neither a name nor an address", { $0.flow(to: Places.nowhere) }, { $0.flow(to: Places.nowhere) }),
        // Two holds, since an answer to one may not be offered for the other, and one thing to look over.
        FlowPair("the score and the person's rule", { $0.flow() }, { $0.flow(reason: .rule) }),
        FlowPair("a session whose project was learned in between", {
            $0.flow(Holder.session(project: .unknown(.notReported)))
        }, { $0.flow() }),
    ]

    @Test(arguments: together)
    func `flows of one program to one place are one item, whatever held them`(_ pair: FlowPair) throws {
        var bench = ReviewBench()
        try bench.see(pair.first(&bench.flows))
        try bench.see(pair.second(&bench.flows))
        #expect(bench.queue.items.map(\.flows) == [2])
    }

    @Test func `an item says that nobody was asked, until a hold of it is shown`() throws {
        var bench = ReviewBench()
        bench.flows = HoldBench(hasApp: false)
        bench.end(bench.flows.hold(bench.flows.flow()).ends)
        #expect(bench.queue.items.map(\.cause) == [.held(.noApp(.stop), wasShown: false)])
        bench.flows = HoldBench()
        bench.flows.clock.advance(seconds: 1)
        let hold = try bench.flows.wait(bench.flows.flow())
        bench.end(bench.flows.answer(hold, .allowOnce).ends)
        #expect(bench.queue.items.map(\.cause) == [.held(.allowedOnce, wasShown: true)])
    }

    @Test func `a browser has one item however many sites it was held at`() throws {
        var bench = ReviewBench()
        for host in ["a.example", "b.example", "c.example"] {
            let site = bench.flows.flow(.app(signature: Holder.app), to: Fixture.named(host), isBrowser: true)
            try bench.see(site)
        }
        #expect(bench.queue.items.map(\.flows) == [3])
        #expect(bench.queue.items.first?.offers == [])
        #expect(bench.queue.cards(bench.context).flatMap(\.lines).map(\.destination) == [nil])
    }

    @Test func `the retries Keep stopped covers are counted on the item its answer left`() throws {
        var bench = ReviewBench()
        // 33 flows of one session are two holds, both kept stopped by one answer.
        let hold = try bench.flows.wait(bench.flows.flow())
        for _ in 0 ..< 32 {
            bench.flows.hold(bench.flows.flow())
        }
        bench.end(bench.flows.answer(hold, .keepStopped).ends)
        #expect(bench.queue.items.map(\.flows) == [33])
        bench.flows.clock.advance(seconds: 9)
        let stop = try #require(bench.flows.hold(bench.flows.flow()).keptStop)
        bench.queue.count(stop)
        #expect(bench.queue.items.map(\.flows) == [34])
        #expect(bench.queue.items.map(\.lastSeen) == [bench.flows.clock.now.wall])
        // A stop by an answer whose item has gone is counted nowhere.
        bench.queue.count(KeptStop(hold: HoldID(rawValue: Fixture.id(1)), flow: stop.flow, stopped: stop.stopped))
        #expect(bench.queue.items.map(\.flows) == [34])
    }

    /// A flow the person's own rule notes still goes through, and the answer still stops the others.
    @Test func `a note after Keep stopped leaves the item to count the retries still stopped`() throws {
        var bench = ReviewBench()
        let hold = try bench.flows.wait(bench.flows.flow())
        bench.end(bench.flows.answer(hold, .keepStopped).ends)
        try bench.see(bench.flows.flow(reason: .rule))
        #expect(bench.queue.items.map(\.cause) == [.noted])
        let stop = try #require(bench.flows.hold(bench.flows.flow()).keptStop)
        bench.queue.count(stop)
        #expect(bench.queue.items.map(\.flows) == [3])
    }

    /// The filter's messages about holds and its journal of flows come by different ways, so one may be late.
    @Test func `an item that comes late is counted, and does not change what happened last`() throws {
        var bench = ReviewBench()
        let late = bench.flows.flow()
        bench.flows.clock.advance(seconds: 5)
        let hold = try bench.flows.wait(bench.flows.flow())
        bench.end(bench.flows.answer(hold, .keepStopped).ends)
        let last = try #require(bench.queue.items.first)
        try bench.see(late)
        let item = try #require(bench.queue.items.first)
        #expect(bench.queue.items.count == 1)
        #expect(item.cause == .held(.keptStopped, wasShown: true))
        #expect(item.hold == hold)
        #expect(item.flows == 2)
        #expect(item.firstSeen == late.paused.wall)
        #expect(item.lastSeen == last.lastSeen)
    }

    // MARK: How long an item waits

    @Test func `an item leaves undecided seven days after it was first seen, and not a microsecond before`() throws {
        var bench = ReviewBench()
        try bench.note("a.example")
        let first = bench.queue.items[0].firstSeen
        #expect(bench.queue.nextExpiry == first.adding(microseconds: 7 * ReviewBench.day))
        bench.flows.clock.advance(microseconds: 5 * ReviewBench.day)
        // A repeat gives it no more time.
        try bench.note("a.example")
        try bench.note("b.example")
        bench.flows.clock.advance(microseconds: 2 * ReviewBench.day - 1)
        let early = bench.queue.expire(at: bench.flows.clock.now.wall)
        #expect(early.isEmpty)
        bench.flows.clock.advance(microseconds: 1)
        let left = bench.queue.expire(at: bench.flows.clock.now.wall)
        #expect(left.map(\.outcome) == [.undecided])
        #expect(left.map(\.item.flows) == [2])
        #expect(bench.queue.items.count == 1)
    }

    @Test func `a flow seen after its item's seven days starts another`() throws {
        var bench = ReviewBench()
        try bench.note("a.example")
        bench.flows.clock.advance(microseconds: 7 * ReviewBench.day)
        let left = try bench.note("a.example")
        #expect(left.map(\.outcome) == [.undecided])
        #expect(bench.queue.items.map(\.firstSeen) == [bench.flows.clock.now.wall])
        #expect(bench.queue.items.map(\.flows) == [1])
    }

    @Test func `the 1,001st item sends the oldest to history undecided`() throws {
        var bench = ReviewBench()
        for index in 0 ..< 1000 {
            bench.flows.clock.advance(microseconds: 1)
            let left = try bench.note("h\(index).example")
            #expect(left.isEmpty)
        }
        let oldest = try #require(bench.queue.items.first)
        bench.flows.clock.advance(microseconds: 1)
        // A repeat takes no place.
        let repeated = try bench.note("h1.example")
        #expect(repeated.isEmpty)
        let left = try bench.note("one-more.example")
        #expect(left == [ReviewedItem(item: oldest, outcome: .undecided)])
        #expect(bench.queue.items.count == 1000)
    }

    @Test func `a stream of notes never holds more than 1,000, and every item that leaves is given back once`() throws {
        var random = TableRandom(seed: 11)
        var bench = ReviewBench()
        var left: [ReviewItemID] = []
        var flows = 0
        for _ in 0 ..< 6000 {
            bench.flows.clock.advance(microseconds: Int64(random.below(400_000_000)))
            let gone = try bench.note("h\(random.below(4000)).example", by: Holder.session(Int32(random.below(3))))
            left += gone.map(\.item.id)
            flows += gone.map(\.item.flows).reduce(0, +)
            #expect(bench.queue.items.count <= ReviewQueue.mostWaiting)
        }
        #expect(!left.isEmpty)
        #expect(Set(left).count == left.count)
        #expect(Set(left).isDisjoint(with: bench.queue.items.map(\.id)))
        #expect(flows + bench.queue.items.map(\.flows).reduce(0, +) == 6000)
    }

    @Test func `a queue read back from storage goes on as it was`() throws {
        var bench = ReviewBench()
        try bench.note("a.example")
        bench.flows.clock.advance(seconds: 1)
        try bench.see(bench.flows.flow(to: Fixture.named("b.example"), reason: .lockdown), .stop)
        bench.flows.clock.advance(seconds: 1)
        let hold = try bench.flows.wait(bench.flows.flow(to: Fixture.named("c.example")))
        bench.end(bench.flows.answer(hold, .keepStopped).ends)
        let items = bench.queue.items
        #expect(items.map(\.cause) == [.noted, .stopped, .held(.keptStopped, wasShown: true)])
        let stored = try JSONEncoder().encode(Array(items.reversed()))
        bench.queue = try ReviewQueue(JSONDecoder().decode([ReviewItem].self, from: stored))
        #expect(bench.queue.items == items)
        try bench.note("a.example")
        #expect(bench.queue.items.map(\.id) == items.map(\.id))
        // The same item twice is one.
        #expect(ReviewQueue(items + items).items == items)
    }

    @Test func `a stored queue over the limit loses no item unsaid`() throws {
        var bench = ReviewBench()
        for index in 0 ..< 1000 {
            bench.flows.clock.advance(microseconds: 1)
            try bench.note("h\(index).example")
        }
        var older = ReviewBench()
        let extra = ReviewItem(
            id: ReviewItemID(rawValue: Fixture.id(1)), older.flows.flow(.program), decided: .note
        )
        bench.queue = try ReviewQueue(bench.queue.items + [#require(extra)])
        #expect(bench.queue.items.count == 1001)
        let left = try bench.note("h5.example")
        #expect(left.map(\.item) == [extra])
        #expect(bench.queue.items.count == ReviewQueue.mostWaiting)
    }
}
