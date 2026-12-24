// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import Testing

/// When a user of a place was last seen there, and whether it is there now.
struct DestinationLedgerOpenNowTests {
    /// One connection that began at 10 and that nobody said has ended, last seen at 100.
    struct Case: Sendable, CustomTestStringConvertible {
        let testDescription: String
        var interval: Duration? = .seconds(5)
        /// How far the connections were read, each a watermark: `nil` for one that says they were not.
        var read: [Double?] = [100]
        var gaps: [ClosedRange<Double>] = []
        var dayStart = 0.0
        let isOpenNow: Bool
    }

    static let cases = [
        Case(testDescription: "seen at the last look", isOpenNow: true),
        Case(testDescription: "read to its next look and the allowance", read: [107], isOpenNow: true),
        Case(testDescription: "read past them", read: [107.5], isOpenNow: false),
        Case(testDescription: "read past them, and told again of less", read: [107.5, 100], isOpenNow: false),
        Case(testDescription: "not read", read: [nil], isOpenNow: false),
        Case(testDescription: "nothing says how far it was read", read: [], isOpenNow: false),
        Case(testDescription: "told of every change, read long past it", interval: nil, read: [9000], isOpenNow: true),
        Case(testDescription: "told of every change, not read", interval: nil, read: [nil], isOpenNow: true),
        Case(testDescription: "told of every change, and no watermark", interval: nil, read: [], isOpenNow: false),
        Case(testDescription: "a gap since", interval: nil, read: [120], gaps: [101 ... 110], isOpenNow: false),
        Case(testDescription: "a gap from that very look", read: [100], gaps: [100 ... 110], isOpenNow: false),
        Case(testDescription: "a gap before it", read: [100], gaps: [20 ... 30], isOpenNow: true),
        Case(testDescription: "a gap since, then an earlier one", gaps: [100 ... 110, 20 ... 30], isOpenNow: false),
        // The day began after the gap, which no total of it speaks of. Nobody saw the connection since all the same.
        Case(
            testDescription: "a gap over before the day began",
            interval: nil, read: [200], gaps: [101 ... 110], dayStart: 150, isOpenNow: false
        ),
    ]

    @Test(arguments: cases)
    func `a user is at a place now by the Agents list's rule`(_ one: Case) throws {
        let record = try Record(Actors.app("app-a"), Places.service("svc-a")).open(at: 100).with {
            $0.interval = one.interval
        }
        let marks = one.read.map { read in
            BurstGrouper.Input.watermark(Watermark(
                connections: read.map { .known(Clock.at($0)) } ?? .unknown(.notReported),
                processes: .unknown(.notCovered),
                now: Clock.at(read ?? 100)
            ))
        }
        let inputs = try [record.input] + one.gaps.map { try Marks.gap($0.lowerBound, $0.upperBound) } + marks
        let entry = try Ledgers.only(Ledgers.day(inputs, start: one.dayStart))
        #expect(entry.users.named.map(\.isOpenNow) == [one.isOpenNow])
        #expect(entry.openConnections == 1)
        guard marks.count < 2 else { return }
        let today = ActorsToday(inputs, dayStart: Clock.at(one.dayStart), at: Clock.at(one.dayStart))
        #expect(today.actors.map(\.isOnlineNow) == [one.isOpenNow])
    }

    @Test func `a user is at a place now while any of its connections there is`() throws {
        let (app, other) = try (Actors.app("app-a"), Actors.app("app-b"))
        let place = try Places.service("svc-a")
        let day = try Ledgers.day(of: [
            Record(app, place).open(at: 100), Record(app, place).with { $0.end = 140 },
            Record(other, place).with { $0.firstSeen = 11 },
        ], and: [Marks.watermark(150)])
        let users = try Ledgers.only(day).users.named
        #expect(users.map(\.isOpenNow) == [true, false])
        #expect(users.map(\.lastSeen) == [Clock.at(140), Clock.at(20)])
    }

    /// The last sighting is of a connection that was open, never the moment one was found gone, and is no earlier than
    /// the day.
    @Test func `a user was last seen when its connection was last known to be open`() throws {
        let record = try Record(Actors.app("app-a"), Places.service("svc-a")).with { $0.lastSeen = 15 }
        let before = record.open(at: -5).with { $0.firstSeen = -50 }
        for (record, lastSeen) in [(record, 20.0), (record.with { $0.endIsExact = false }, 15), (before, 0)] {
            let user = try #require(Ledgers.only(Ledgers.day(of: [record])).users.named.first)
            #expect(user.lastSeen == Clock.at(lastSeen))
        }
    }

    /// The two pages cannot disagree: over generated days, an actor the Agents list says is online now is at some place
    /// now by the ledger, and no other is.
    @Test func `an actor is at a place now exactly when the Agents list says that it is online`() throws {
        var reached = [true: 0, false: 0]
        for offset in 0 ..< DestinationLedgerPropertyTests.count {
            let seed = DestinationLedgerPropertyTests.firstSeed &+ UInt64(offset)
            let day = try GeneratedDay(seed: seed)
            let inputs = day.calls.flatMap(\.self)
            // The list reads the last watermark and the ledger the furthest, which are one where the day ends as a
            // source ends it (`GeneratedDay.init`).
            guard inputs.compactMap(\.readThrough).max() == inputs.last?.readThrough else { continue }
            let today = ActorsToday(inputs, dayStart: Clock.at(day.start), at: Clock.at(day.start))
            let users = Ledgers.day(inputs, start: day.start).entries.flatMap(\.users.named)
            for actor in today.actors where actor.subject.account == .person {
                // The ledger's users are the actor's, whichever of its sessions; the list has a row for each.
                let isOnline = today.actors.contains { $0.isOnlineNow && Self.areOneActor($0.subject, actor.subject) }
                let isOpen = users.contains { $0.isOpenNow && Self.areOneActor($0.subject, actor.subject) }
                guard isOnline == isOpen else {
                    Issue.record("seed \(seed): online in the Agents list \(isOnline), at a place now \(isOpen)")
                    return
                }
                reached[isOpen, default: 0] += 1
            }
        }
        if DestinationLedgerPropertyTests.count >= 100 {
            #expect(reached.values.allSatisfy { $0 > 0 }, "the days reach only one answer")
        }
    }

    private static func areOneActor(_ one: Subject, _ two: Subject) -> Bool {
        one.id == two.id && one.account == two.account
    }
}

private extension BurstGrouper.Input {
    /// How far a watermark says the connections were read.
    var readThrough: Date? {
        guard case let .watermark(mark) = self, case let .known(through) = mark.connections else { return nil }
        return through
    }
}
