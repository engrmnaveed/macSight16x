// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import SightPolicy
import Testing

/// Who an actor is talking to now (M2-14): where its open connection goes, by the reading the timeline has, and not
/// said while the connections are read less far than now.
struct ActorsTodayTalkingTests {
    /// What the policy decided for a connection, how its hold ended when it had one, and whether data goes over it.
    struct Decided: Sendable {
        let verdict: Verdict?
        let outcome: HoldFacts.Outcome?
        let goesThrough: Bool

        init(_ verdict: Verdict?, _ outcome: HoldFacts.Outcome?, goesThrough: Bool) {
            self.verdict = verdict
            self.outcome = outcome
            self.goesThrough = goesThrough
        }
    }

    /// A connection of `app` still open, first seen at `start` and last at `seen`, that had carried `sent` bytes by
    /// each of the moments given.
    static func open(
        _ app: Subject,
        _ place: Destination,
        from start: Double,
        moved moments: [Double] = []
    ) throws -> [BurstGrouper.Input] {
        let id = ConnectionID()
        let opened = try Flow.record(id, subject: app, destination: place, bytes: carried(0), firstSeen: start)
        return try [.connection(opened)] + moments.enumerated().map { number, moment in
            try .connection(Flow.record(
                id, subject: app, destination: place, bytes: carried(UInt64(number + 1) * 10), firstSeen: start,
                lastSeen: moment
            ))
        }
    }

    static func carried(_ sent: UInt64) -> Observed<ByteCounts> {
        .known(ByteCounts(sent: sent, received: 0))
    }

    static func talking(_ app: Subject, _ inputs: [BurstGrouper.Input], at moment: Double = 100) -> Destination? {
        ActorsToday(inputs + [Marks.watermark(moment)], dayStart: Clock.start, at: Clock.at(moment)).open(app)?.latest
    }

    @Test func `it is where the one open connection goes, and nowhere once that has ended`() throws {
        let app = try Subjects.observed("app-a")
        let (place, other) = try (Places.service("svc-a"), Places.service("svc-b"))
        let open = try Self.open(app, place, from: 10)
        let ended = try Flow.ended(app, other, from: 20, to: 90)
        #expect(Self.talking(app, open + [ended]) == place)
        #expect(Self.talking(app, [ended]) == nil)
        #expect(Self.talking(app, []) == nil)
        #expect(try Self.talking(Subjects.observed("app-b"), open) == nil)
    }

    @Test func `of several open, it is the one that was active last, whichever opened last`() throws {
        let app = try Subjects.observed("app-a")
        let (first, second) = try (Places.service("svc-a"), Places.service("svc-b"))
        let quiet = try Self.open(app, second, from: 30)
        let busy = try Self.open(app, first, from: 10, moved: [40])
        #expect(Self.talking(app, busy + quiet) == first)
        #expect(Self.talking(app, quiet + busy) == first)
        // A later sighting that carries nothing more is not activity (`FollowedConnection.latestActivity`).
        let seenAgain = try Self.open(app, first, from: 10)
        #expect(Self.talking(app, seenAgain + quiet) == second)
    }

    /// A sighting that carries nothing more is not activity, however late it is and however many there are, so the
    /// quiet one is not the one that is talked over.
    @Test func `it is the one active last, and not the one seen last`() throws {
        let app = try Subjects.observed("app-a")
        let (busy, quiet) = try (Places.service("svc-a"), Places.service("svc-b"))
        let id = ConnectionID()
        let sightings = try [20.0, 60, 95].map { seen in
            try BurstGrouper.Input.connection(Flow.record(
                id, subject: app, destination: quiet, bytes: Self.carried(5), firstSeen: 20, lastSeen: seen
            ))
        }
        let inputs = try Self.open(app, busy, from: 10, moved: [40]) + sightings
        #expect(Self.talking(app, inputs) == busy)
        #expect(Self.talking(app, inputs.reversed()) == busy)
    }

    /// Two that were active at one moment are told apart by which was read later, and not by which came first: the
    /// one that a later record says is still there is the one Sight knows more lately to be open.
    @Test func `of two active at one moment it is the one read later`() throws {
        let app = try Subjects.observed("app-a")
        for (late, early) in [("svc-a", "svc-b"), ("svc-b", "svc-a")] {
            let id = ConnectionID()
            let sightings = try [10.0, 60].map { seen in
                try BurstGrouper.Input.connection(Flow.record(
                    id, subject: app, destination: Places.service(late), bytes: Self.carried(0), firstSeen: 10,
                    lastSeen: seen
                ))
            }
            let inputs = try Self.open(app, Places.service(early), from: 10) + sightings
            #expect(try Self.talking(app, inputs) == Places.service(late))
            #expect(try Self.talking(app, inputs.reversed()) == Places.service(late))
        }
    }

    /// Of the connections that stay on this Mac, the same: active last, let through, and not said when read less far.
    @Test func `inside this Mac it is the last of those that stay on it`() throws {
        let app = try Subjects.observed("app-a")
        let (one, two) = (Places.thisMac(5432), Places.thisMac(8080))
        let away = try Self.open(app, Places.service("svc-a"), from: 40)
        let inside = try Self.open(app, one, from: 10, moved: [30]) + Self.open(app, two, from: 20)
        let held = try BurstGrouper.Input.connection(Flow.record(
            subject: app, destination: Places.thisMac(9000), firstSeen: 50, verdict: .hold
        ))
        func today(_ inputs: [BurstGrouper.Input], at moment: Double = 100) -> ActorsToday {
            ActorsToday(inputs + [Marks.watermark(100)], dayStart: Clock.start, at: Clock.at(moment))
        }
        let all = today(away + inside + [held])
        #expect(all.openHere(app)?.latest == one)
        #expect(all.openHere(app)?.sum.connections == 2 && all.open(app)?.sum.connections == 3, "and none is held")
        #expect(try all.open(app)?.latest == Places.service("svc-a"))
        #expect(today(away).openHere(app) == nil)
        #expect(today(inside, at: 221).openHere(app) == nil)
    }

    /// Two that were active at one moment: the one whose record the timeline reads last, however the inputs came.
    @Test func `with nothing between two it is always the same one`() throws {
        let app = try Subjects.observed("app-a")
        var random = SplitMix(seed: 11)
        let inputs = try (1 ... 6).flatMap { try Self.open(app, Places.service("svc-\($0)"), from: 10) }
        let one = try #require(Self.talking(app, inputs))
        for _ in 0 ..< 10 {
            #expect(Self.talking(app, inputs.shuffled(using: &random)) == one)
        }
    }

    /// Nothing goes over a connection that is held or was stopped, however long its program keeps it open. Activity
    /// says "tried to send" of one, and the hold prompt may be on screen beside the row that would say "Talking to".
    @Test(arguments: [
        Decided(nil, nil, goesThrough: true), Decided(.pass, nil, goesThrough: true),
        Decided(.note, nil, goesThrough: true), Decided(.stop, nil, goesThrough: false),
        Decided(.hold, nil, goesThrough: false), Decided(.hold, .waiting, goesThrough: false),
        Decided(.hold, .stoppedAtTimeout, goesThrough: false), Decided(.stop, .stoppedAtTimeout, goesThrough: false),
        Decided(.hold, .keptStoppedByYou, goesThrough: false), Decided(.pass, .allowedOnce, goesThrough: true),
        Decided(.hold, .allowedOnce, goesThrough: true), Decided(.pass, .allowedForSession, goesThrough: true),
        Decided(.pass, .addedToScope, goesThrough: true), Decided(.stop, .allowedOnce, goesThrough: false),
    ])
    func `one the policy does not let through is no place it is talking to`(_ decided: Decided) throws {
        let app = try Subjects.observed("app-a")
        let (place, other) = try (Places.service("svc-a"), Places.service("svc-b"))
        let hold = decided.outcome.map { HoldFacts(id: HoldID(), attempted: .known(1_200_000), outcome: $0) }
        let later = try BurstGrouper.Input.connection(Flow.record(
            subject: app, destination: place, firstSeen: 50, verdict: decided.verdict, hold: hold
        ))
        #expect(Self.talking(app, [later]) == (decided.goesThrough ? place : nil))
        // Another that is let through is the one it is talking to, though it was active before.
        let open = try Self.open(app, other, from: 10)
        #expect(Self.talking(app, open + [later]) == (decided.goesThrough ? place : other))
        let today = ActorsToday([later, Marks.watermark(100)], dayStart: Clock.start, at: Clock.at(100))
        #expect(today.actor(app)?.isOnlineNow == true, "what the Agents list reads is as it was")
    }

    /// Nothing the person's policy says is of another account's connection (`../decisions.md` #62 a).
    @Test func `another account's connection is never read as held or stopped`() throws {
        let other = try Actors.otherAccount()
        let address = try Places.address(.ipv4(203, 0, 113, 9))
        let stopped = try BurstGrouper.Input.connection(Flow.record(
            subject: other, destination: address, firstSeen: 50, verdict: .stop
        ))
        #expect(Self.talking(other, [stopped]) == address)
    }

    @Test func `a place that is not kept is where it goes too`() throws {
        let app = try Subjects.observed("app-a")
        #expect(try Self.talking(app, Self.open(app, .notKept, from: 10))?.naming == .notKept)
    }

    /// Two minutes is the most the pages take for read up to now (`CoveredTime.mostUnread`).
    @Test func `it is not said while the connections are read less far than now, or were never read`() throws {
        let app = try Subjects.observed("app-a")
        let place = try Places.service("svc-a")
        let open = try Self.open(app, place, from: 10)
        func said(readThrough: Double, at moment: Double) -> Destination? {
            ActorsToday(open + [Marks.watermark(readThrough)], dayStart: Clock.start, at: Clock.at(moment))
                .open(app)?.latest
        }
        #expect(said(readThrough: 100, at: 220) == place)
        #expect(said(readThrough: 100, at: 221) == nil)
        #expect(ActorsToday(open, dayStart: Clock.start, at: Clock.at(100)).open(app) == nil)
        let today = ActorsToday(open + [Marks.watermark(100)], dayStart: Clock.start, at: Clock.at(221))
        #expect(today.actor(app)?.isOnlineNow == true, "what the Agents list reads is as it was")
    }

    /// Over the grouper's generated streams: an actor is said to be talking when a line of Activity that flows says it
    /// is, never when each line of it that is open is held or stopped, and only to a place an open line names.
    @Test func `it is a place Activity says the actor is talking to`() throws {
        var (talking, blocked) = (0, 0)
        for offset in 0 ..< BurstGrouperPropertyTests.count {
            let seed = BurstGrouperPropertyTests.firstSeed &+ UInt64(offset)
            let stream = try GeneratedStream(seed: seed)
            let inputs = stream.calls.flatMap(\.self)
            var lines: [BurstKey.Subject: [Burst]] = [:]
            if let watermark = ActorsTodayPropertyTests.watermark(of: inputs) {
                let bursts = BurstGrouper.group(inputs, configuration: stream.configuration)
                lines = Dictionary(
                    grouping: bursts.filter { $0.connections > 0 && $0.isTalking(at: watermark) },
                    by: { BurstKey.Subject($0.subject) }
                )
            }
            let dayStart = ActorsTodayPropertyTests.firstSeen(of: inputs) ?? Clock.start
            let today = ActorsToday(inputs, dayStart: dayStart, at: dayStart, configuration: stream.configuration)
            for actor in today.actors {
                let open = lines[BurstKey.Subject(actor.subject)] ?? []
                let said = today.open(actor.subject).map { BurstKey.Destination($0.latest.naming) }
                let isNamed = said.map(open.map { BurstKey.Destination($0.destination.naming) }.contains) ?? true
                let isBlocked = open.allSatisfy(Self.isBlocked)
                let agrees = said == nil ? !open.contains(where: Self.flows) : !isBlocked
                guard isNamed, agrees, actor.isOnlineNow == !open.isEmpty else {
                    Issue.record("seed \(seed): who an actor is talking to is not what Activity says")
                    return
                }
                talking += said == nil ? 0 : 1
                blocked += isBlocked && !open.isEmpty ? 1 : 0
            }
        }
        if BurstGrouperPropertyTests.count >= 100 {
            #expect(talking > 0 && blocked > 0, "the streams reach no open connection, or none that is held or stopped")
        }
    }

    /// Whether every connection of a line was let through, so that whichever is open is too.
    private static func flows(_ line: Burst) -> Bool {
        line.line == .flowing && line.decisions.held == 0 && line.decisions.stopped == 0
    }

    /// Whether every connection of a line is stopped, or waits in its hold.
    private static func isBlocked(_ line: Burst) -> Bool {
        if case let .held(hold) = line.line, hold.outcome != .waiting, line.decisions.stopped < line.connections {
            return false
        }
        return line.decisions.held + line.decisions.stopped == line.connections
    }
}
