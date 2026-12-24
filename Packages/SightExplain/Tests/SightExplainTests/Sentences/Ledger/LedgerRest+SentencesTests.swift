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

    /// On a day of addresses alone this Mac's ports are in no count of places, listed or not.
    @Test(arguments: [(0, 3), (2, 0), (2, 3)])
    func `on a day of addresses this Mac's ports are not among the places counted`(
        _ addresses: Int,
        _ ports: Int
    ) throws {
        let agent = try LedgerWords.claudeCode()
        let records = try LedgerSummarySampledTests.addresses(addresses, by: agent)
            + LedgerSummarySampledTests.ports(ports, by: agent)
        let limits = Ledgers.limits(places: 0, thisMacPorts: 0)
        let lines = try Ledgers.day(of: records, limits: limits).placesNotListed(context: LedgerWords.context)
        #expect(lines.map(\.text) == (addresses == 0 ? [] : ["And at least 2 more places, not listed here."]))
        let named = try records + [Record(agent, Places.service("svc-a"))]
        let all = try Ledgers.day(of: named, limits: limits).placesNotListed(context: LedgerWords.context)
        #expect(all.first?.text == "And at least \(addresses + ports + 1) more places, not listed here.")
    }

    /// A list by program names no program of another account, so it says how many places it has no row for, listed by
    /// the day or not.
    @Test func `under a list by program every place of another account is counted`() throws {
        let another = try Actors.otherAccount()
        let records = try LedgerSummarySampledTests.addresses(3, by: another)
            + LedgerSummarySampledTests.addresses(1, by: LedgerWords.claudeCode())
        for most in [0, 2, 3] {
            let day = try Ledgers.day(of: records, limits: Ledgers.limits(anotherAccountsPlaces: most))
            #expect(day.placesNotListed(byProgram: true, context: LedgerWords.context).map(\.text)
                == ["And at least 3 more places of another account, not listed here."])
            #expect(day.placesNotListed(context: LedgerWords.context).isEmpty == (most == 3))
        }
        let told = try Ledgers.day(of: [Record(another, Places.address(.ipv4(192, 0, 2, 17)))])
        #expect(told.placesNotListed(byProgram: true, context: LedgerWords.context).map(\.text)
            == ["And 1 more place of another account, not listed here."])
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
            "Among them, 1 connection was noted as a first contact.",
        ])
        let more = one + one.map { record in record.with { $0.id = ConnectionID() } }
        #expect(try Self.lines(more).dropFirst() == [
            "Among them, 2 connections were stopped.",
            "Among them, 2 connections are held.",
            "Among them, 2 connections were noted as first contacts.",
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
            "Among them, 1 connection was held, and its answer isn't known.",
        ])
        #expect(try Self.lines(unanswered + unanswered.map { $0.with { $0.id = ConnectionID() } }).last
            == "Among them, 2 connections were held, and their answers aren't known.")
    }

    /// The count is of the first contacts that were noted, and says no more than that: another may have been let
    /// through. A note that is no first contact is counted with them, in a line of its own.
    @Test func `a first contact is counted where it was noted, and every note is counted`() throws {
        let contact = try Record.contact(forActor: .known(true), forMac: .known(true))
        let letThrough = try Self.hosts(1) { $0.firstContact = contact }
        let noted = try Self.hosts(1) {
            $0.verdict = .note
            $0.firstContact = contact
        }
        let plain = try Self.hosts(1) { $0.verdict = .note }
        let first = "Among them, 1 connection was noted as a first contact."
        #expect(try Self.lines(letThrough).count == 1)
        #expect(try Self.lines(letThrough + noted).dropFirst() == [first])
        #expect(try Self.lines(plain).dropFirst() == ["Among them, 1 connection was noted."])
        #expect(try Self.lines(letThrough + noted + plain).dropFirst()
            == ["Among them, 2 connections were noted.", first])
    }

    /// What was decided for one connection, in every way a record can say it.
    struct Decided: Sendable {
        let verdict: Verdict?
        let hold: HoldFacts.Outcome?
        let isOpen: Bool
        let isNew: Bool

        static let all = ([nil] + Verdict.allCases.map(Optional.some)).flatMap { verdict in
            ([nil] + HoldFacts.Outcome.allCases.map(Optional.some)).flatMap { hold in
                [false, true].flatMap { isOpen in
                    [false, true].map { Decided(verdict: verdict, hold: hold, isOpen: isOpen, isNew: $0) }
                }
            }
        }

        func record() throws -> Record {
            try LedgerRestSentencesTests.hosts(1) {
                $0 = isOpen ? $0.open(at: 20) : $0
                $0.verdict = verdict
                $0.hold = hold.map(LedgerRestSentencesTests.hold)
                if isNew {
                    $0.firstContact = try Record.contact(forActor: .known(true), forMac: .known(true))
                }
            }[0]
        }
    }

    /// The end of the line that speaks of a place whose row has a word, or `nil` for a word not worth a look.
    static func line(for word: VerdictWord) -> String? {
        switch word {
        case .stopped, .stoppedByYou: "stopped."
        case .held: "held."
        case .heldAnswerNotKnown: "known."
        case .new: "contact."
        case .noted: "noted."
        case .inScope, .allowed, .notAConnection, .notDecided: nil
        }
    }

    /// Nothing worth a look is behind the limit without a word: whatever word a place's row would have, a line tells
    /// of it.
    @Test func `each place a row would mark has its line among those not listed`() throws {
        var seen: Set<VerdictWord> = []
        for decided in Decided.all {
            let record = try decided.record()
            let word = try VerdictWord(LedgerWords.entry([record]))
            seen.insert(word)
            guard let end = Self.line(for: word) else { continue }
            #expect(try Self.lines([record]).contains { $0.hasSuffix(end) }, "\(word): \(decided)")
        }
        // Every word but the one of an event, and the one that takes a reason to earn.
        #expect(seen == Set(VerdictWord.allCases).subtracting([.notAConnection, .inScope]))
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
