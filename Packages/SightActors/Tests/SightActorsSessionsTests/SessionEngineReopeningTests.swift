// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

/// What a second opening does to sessions (actors-and-agents §4, "A second opening"), one rule a test: the gap before
/// it ends when observing is known to have resumed, and what it finds ended, ended inside that gap.
@Suite("Session engine: second openings")
struct SessionEngineReopeningTests {
    /// A first stream: two agents and a shell in its opening, then a change of the shell's folder at +1. The first
    /// agent's session is fed by a source that tells working from waiting (connections, from M2-07).
    struct FirstStream {
        var world = EngineWorld()
        var engine: Engine
        let stays: ProcessKey
        let goes: ProcessKey
        let shell: ProcessKey

        init(startsAreExact: Bool) {
            engine = Engine.fixture(startsAreExact: startsAreExact, opened: false)
            stays = world.start(700, .agent)
            goes = world.start(701, .agent)
            shell = world.start(702, .shell)
            world.events.append(.resynchronized)
            world.tick()
            world.chdir(shell, "/Users/example/dev/storefront")
            var applied = 0
            engine.run(world, from: &applied)
            engine.sessions[engineRoot(stays)]?.activity.cover(.connection)
        }

        /// The time `seconds` after the stream began.
        func at(_ seconds: TimeInterval) -> Date {
            EngineWorld.base.addingTimeInterval(seconds)
        }
    }

    @Test func `with exact times, the gap ends at the first moment the new stream reports after its opening`() throws {
        // The owner subscribes again at +1. The second agent exits unseen at +600. The new stream's opening gives each
        // record its own last sighting, the agent's from +0 and the shell's from +1, and its first news comes at +701.
        var first = FirstStream(startsAreExact: true)
        var engine = first.engine
        engine.beginOpening(after: .notRunning)
        try engine.apply(.appeared(#require(first.world.records[first.stays])))
        try engine.apply(.appeared(#require(first.world.records[first.shell])))
        engine.apply(.resynchronized)

        // When observing resumed is not known yet: nothing is read, ended or idle.
        engine.settle()
        #expect(engine.isInRun)
        #expect(engine.session(first.goes)?.life == .running(heldOpenBy: .root))
        #expect(engine.idleness(of: engineRoot(first.stays)) == nil)

        first.world.tick(700)
        first.world.chdir(first.shell, "/Users/example/dev/acme-api")
        try engine.apply(#require(first.world.events.last))
        engine.settle()

        let gap = try #require(ObservationGap(from: first.at(1), to: first.at(701), reason: .notRunning))
        #expect(!engine.isInRun)
        #expect(engine.session(first.goes)?.end == AgentSession.End(
            lastSeen: first.at(0), foundGone: first.at(701), isExact: false, isInsideGap: true
        ))
        #expect(engine.session(first.stays)?.gaps == AgentSession.Gaps(count: 1, latest: gap))
        #expect(engine.idleness(of: engineRoot(first.stays)) == .notIdle(quietSince: first.at(701)))
        #expect(engine.eventsAfterSettle == 0)
    }

    @Test func `a gap that ends the wait is read at its end, not at a start from before the subscription`() throws {
        // The new subscriber falls behind before it reads more than the opening: its gap starts at the last moment it
        // was given, +1, from before it subscribed, and ends at +701, when observing had resumed.
        var first = FirstStream(startsAreExact: true)
        var engine = first.engine
        engine.beginOpening(after: .notRunning)
        let opening = try [first.stays, first.shell].map { key in
            try ProcessEvent.appeared(#require(first.world.records[key]))
        }
        opening.forEach { engine.apply($0) }
        engine.apply(.resynchronized)
        first.world.tick(700)
        try engine.apply(.gap(#require(ObservationGap(
            from: first.at(1), to: first.at(701), reason: .subscriberFellBehind
        ))))
        opening.forEach { engine.apply($0) }
        engine.apply(.resynchronized)

        #expect(!engine.isInRun)
        #expect(engine.session(first.goes)?.end == AgentSession.End(
            lastSeen: first.at(0), foundGone: first.at(701), isExact: false, isInsideGap: true
        ))
    }

    @Test(arguments: [GapReason.sourceFailed, .subscriberFellBehind])
    func `an event at the very moment a gap that ends the wait ends at is not late`(reason: GapReason) throws {
        // The gap closes what came before it, not the moment it ends at, as anywhere else in a stream.
        var first = FirstStream(startsAreExact: true)
        var engine = first.engine
        engine.beginOpening(after: .notRunning)
        let opening = try [first.stays, first.shell].map { key in
            try ProcessEvent.appeared(#require(first.world.records[key]))
        }
        opening.forEach { engine.apply($0) }
        engine.apply(.resynchronized)
        first.world.tick(700)
        try engine.apply(.gap(#require(ObservationGap(from: first.at(1), to: first.at(701), reason: reason))))
        if reason.startsResync {
            opening.forEach { engine.apply($0) }
            engine.apply(.resynchronized)
        }
        let started = first.world.start(703, .agent)
        try engine.apply(#require(first.world.events.last))
        engine.settle()

        #expect(engine.session(started)?.firstSeen == first.at(701))
        #expect(engine.eventsAfterSettle == 0)
    }

    @Test func `looking at intervals, the gap ends at the opening's latest moment, read as now`() throws {
        // The same world, from a provider whose opening is its latest look, at +700: what it read carries that time.
        let first = FirstStream(startsAreExact: false)
        var engine = first.engine
        engine.beginOpening(after: .notRunning)
        for key in [first.stays, first.shell] {
            var record = try #require(first.world.records[key])
            record.lastSeen = first.at(700)
            engine.apply(.appeared(record))
        }
        engine.apply(.resynchronized)

        #expect(!engine.isInRun)
        #expect(engine.session(first.goes)?.end == AgentSession.End(
            lastSeen: first.at(0), foundGone: first.at(700), isExact: false, isInsideGap: true
        ))
        #expect(engine.session(first.stays)?.gaps.latest?.to == first.at(700))
        #expect(engine.idleness(of: engineRoot(first.stays)) == .notIdle(quietSince: first.at(700)))
    }

    @Test func `what an opening leaves out ended inside its gap, even a gap that hides no time`() throws {
        // A provider that looks at intervals, whose opening carries nothing later than the first stream's last moment:
        // the gap is no longer than an instant, and the agent the opening leaves out still ended inside it.
        let first = FirstStream(startsAreExact: false)
        var engine = first.engine
        engine.beginOpening(after: .notRunning)
        try engine.apply(.appeared(#require(first.world.records[first.stays])))
        try engine.apply(.appeared(#require(first.world.records[first.shell])))
        engine.apply(.resynchronized)

        #expect(engine.session(first.stays)?.gaps.latest == ObservationGap(
            from: first.at(1), to: first.at(1), reason: .notRunning
        ))
        #expect(engine.session(first.goes)?.end == AgentSession.End(
            lastSeen: first.at(0), foundGone: first.at(1), isExact: false, isInsideGap: true
        ))
    }

    @Test(arguments: [true, false])
    func `an empty opening waits for the new stream's first moment, and what ran before ended inside the gap`(
        startsAreExact: Bool
    ) throws {
        var first = FirstStream(startsAreExact: startsAreExact)
        var engine = first.engine
        engine.beginOpening(after: .notRunning)
        engine.apply(.resynchronized)
        #expect(engine.isInRun)

        first.world.tick(49)
        let started = first.world.start(703, .shell)
        try engine.apply(.appeared(#require(first.world.records[started])))
        engine.settle()

        #expect(!engine.isInRun)
        for root in [first.stays, first.goes] {
            #expect(engine.session(root)?.end == AgentSession.End(
                lastSeen: first.at(0), foundGone: first.at(50), isExact: false, isInsideGap: true
            ))
        }
        #expect(engine.answer(for: started) != nil)
    }

    @Test func `a second opening holds at most the open-record limit and one of its events`() {
        let limit = ProviderStream.openRecordLimit
        var engine = Engine.fixture()
        var world = EngineWorld()
        engine.beginOpening(after: .notRunning)
        let keys = (0 ..< limit + 3).map { world.start(Int32(1000 + $0), .shell) }
        world.events.forEach { engine.apply($0) }
        #expect(engine.heldOpening.count == limit + 1)
        engine.apply(.resynchronized)
        world.tick()
        world.start(Int32(1000 + limit + 3), .shell)
        if let last = world.events.last {
            engine.apply(last)
        }
        engine.settle()
        // What was held is read; what came past the cap was never held, so it is not known.
        #expect(engine.table.runningCount == limit + 2)
        #expect(engine.table.process(keys[limit]) != nil)
        #expect(engine.table.process(keys[limit + 1]) == nil)
    }

    @Test func `a session first found at a second opening is no start, counts the gap and doubts its chain`() throws {
        // An agent started at +20, while the owner was not subscribed; the new stream's first news comes at +701.
        var first = FirstStream(startsAreExact: true)
        var engine = first.engine
        first.world.tick(19)
        let started = first.world.start(703, .agent)
        engine.beginOpening(after: .notRunning)
        try engine.apply(.appeared(#require(first.world.records[first.stays])))
        #expect(engine.isInRun && engine.session(started) == nil)
        try engine.apply(.appeared(#require(first.world.records[started])))
        engine.apply(.resynchronized)
        #expect(engine.isInRun && engine.session(started) == nil)

        first.world.tick(681)
        first.world.chdir(first.shell, "/Users/example/dev/acme-api")
        try engine.apply(#require(first.world.events.last))
        engine.settle()

        let found = try #require(engine.session(started))
        #expect(!found.firstSeenIsStart && !found.chain.isComplete && !found.boundsAreKnown)
        #expect(found.gaps == AgentSession.Gaps(
            count: 1, latest: ObservationGap(from: first.at(1), to: first.at(701), reason: .notRunning)
        ))
    }

    @Test(arguments: [false, true])
    func `a second opening gives the sessions a resync of the same records gives`(startsAreExact: Bool) throws {
        // Looking at intervals, the opening is read at its marker, its latest moment as now; with exact times, at the
        // new stream's first news after it. A resync after a gap ending there gives the same.
        var first = FirstStream(startsAreExact: startsAreExact)
        let given = first.world.time
        first.world.tick(20)
        first.world.exit(first.goes)
        let started = first.world.start(703, .agent, parent: first.stays)
        let opened = first.world.time
        let opening = try [first.stays, started].map { key in
            var record = try #require(first.world.records[key])
            record.lastSeen = opened
            return ProcessEvent.appeared(record)
        }
        first.world.tick()
        first.world.chdir(first.shell, "/Users/example/dev/acme-api")
        let news = try #require(first.world.events.last)

        var reopened = first.engine
        reopened.beginOpening(after: .subscriberFellBehind)
        opening.forEach { reopened.apply($0) }
        reopened.apply(.resynchronized)
        reopened.apply(news)
        reopened.settle()
        var resynced = first.engine
        try resynced.apply(.gap(#require(ObservationGap(
            from: given, to: startsAreExact ? first.world.time : opened, reason: .subscriberFellBehind
        ))))
        opening.forEach { resynced.apply($0) }
        resynced.apply(.resynchronized)
        resynced.apply(news)
        resynced.settle()

        #expect(reopened.sessions == resynced.sessions)
        #expect(reopened.tracked.mapValues(\.answer) == resynced.tracked.mapValues(\.answer))
        #expect(reopened.table == resynced.table)
        #expect(reopened.answer(for: started)?.attribution.session == engineRoot(first.stays))
        #expect(reopened.session(first.stays)?.gaps.latest?.to == (startsAreExact ? first.world.time : opened))
    }
}
