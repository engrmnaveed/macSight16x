// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightExplain
import SightNet
import SightPolicy
import Testing

/// What the list says of the places past the most a day lists.
struct LedgerRestSentencesTests {
    /// The lines under a day that lists one place of each account.
    static func lines(
        _ records: [Record],
        countedPlaces: Int = 65536,
        and others: [BurstGrouper.Input] = []
    ) throws -> [String] {
        let limits = Ledgers.limits(places: 0, anotherAccountsPlaces: 0, countedPlaces: countedPlaces)
        return try Ledgers.day(of: records, and: others, limits: limits)
            .placesNotListed(context: LedgerWords.context).map(\.text)
    }

    static func hosts(_ count: Int, _ change: (inout Record) throws -> Void = { _ in }) throws -> [Record] {
        try (0 ..< count).map {
            try Record(LedgerWords.claudeCode(), Places.host("host-\($0).example")).with(change)
        }
    }

    static func hold(_ outcome: HoldFacts.Outcome) -> HoldFacts {
        HoldFacts(id: HoldID(), attempted: .known(1), outcome: outcome)
    }

    @Test func `a day that lists every place says nothing`() throws {
        #expect(try Ledgers.day(of: Self.hosts(3)).placesNotListed(context: LedgerWords.context).isEmpty)
    }

    @Test func `the rest are counted, and at least when not all were told apart or something was missed`() throws {
        #expect(try Self.lines(Self.hosts(1)) == ["And 1 more place, not listed here."])
        #expect(try Self.lines(Self.hosts(1204)) == ["And 1,204 more places, not listed here."])
        #expect(try Self.lines(Self.hosts(3), countedPlaces: 2) == ["And at least 2 more places, not listed here."])
        #expect(try Self.lines(Self.hosts(3), and: [LedgerWords.gap(100, 200)])
            == ["And at least 3 more places, not listed here."])
    }

    /// Nothing worth a look is behind the limit without a word.
    @Test func `what was stopped, held or new among the rest is said`() throws {
        let one = try [
            Self.hosts(1) { $0.verdict = .stop },
            Self.hosts(1) {
                $0 = $0.open(at: 20)
                $0.verdict = .hold
                $0.hold = Self.hold(.waiting)
            },
            Self.hosts(1) {
                $0.verdict = .note
                $0.firstContact = try Record.contact(forActor: .known(true), forMac: .known(true))
            },
        ].flatMap(\.self)
        #expect(try Self.lines(one) == [
            "And 1 more place, not listed here.",
            "Among them, 1 connection was stopped.",
            "Among them, 1 connection is held.",
            "Among them, 1 connection was a first contact.",
        ])
        let more = one + one.map { record in record.with { $0.id = ConnectionID() } }
        #expect(try Self.lines(more).dropFirst() == [
            "Among them, 2 connections were stopped.",
            "Among them, 2 connections are held.",
            "Among them, 2 connections were first contacts.",
        ])
        #expect(try Self.lines(more, and: [LedgerWords.gap(100, 200)]).dropFirst().first
            == "Among them, at least 2 connections were stopped.")
    }

    /// A hold's stop counts however it was reached, and one that ended is not held any more.
    @Test func `a hold that ended with a stop is counted as stopped, and one let through is not`() throws {
        let kept = try Self.hosts(1) {
            $0.verdict = .stop
            $0.hold = Self.hold(.keptStoppedByYou)
        }
        let timedOut = try Self.hosts(1) {
            $0.verdict = .hold
            $0.hold = Self.hold(.stoppedAtTimeout)
        }
        let allowed = try Self.hosts(1) {
            $0.verdict = .pass
            $0.hold = Self.hold(.allowedOnce)
        }
        let unanswered = try Self.hosts(1) {
            $0.verdict = .hold
            $0.hold = Self.hold(.waiting)
        }
        #expect(try Self.lines(kept + timedOut + allowed + unanswered) == [
            "And 1 more place, not listed here.",
            "Among them, 2 connections were stopped.",
        ])
    }

    /// Decision 62 a: another account's are counted apart, and nothing more is said of them.
    @Test func `another account's places have a line of their own, with nothing of what was decided`() throws {
        let another = try (1 ... 2).map {
            try Record(Actors.otherAccount(), LedgerWords.address($0)).with { $0.verdict = .stop }
        }
        #expect(try Self.lines(another) == ["And 2 more places of another account, not listed here."])
        #expect(try Self.lines([another[0]] + Self.hosts(2)) == [
            "And 2 more places, not listed here.",
            "And 1 more place of another account, not listed here.",
        ])
    }
}
