// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import SightPolicy
import Testing

/// What a row of the destinations list may say of a first contact, and of whose. `DestinationRowTests` holds each
/// answer's words.
struct LedgerFirstSeenTests {
    private static let formatter = LedgerWords.context.formatter

    /// Decision 62 a: another account's place is shown for visibility alone, so its row has no mark and no time of a
    /// first contact, whatever was recorded and decided of its connections.
    @Test(arguments: DestinationRowTests.contacts, [Verdict.note, .pass, .stop, nil])
    func `another account's row says nothing of a first contact`(
        _ contact: DestinationRowTests.Contact,
        _ verdict: Verdict?
    ) throws {
        for destination in try [LedgerWords.address(77), Places.thisMac(5432)] {
            let row = try LedgerWords.row([Record(Actors.otherAccount(), destination).with {
                $0.firstSeen = 0
                $0.verdict = verdict
                $0.firstContact = try Record.contact(forActor: contact.forActor, forMac: contact.forMac)
            }])
            #expect(row.firstSeen == FirstSeenField(kind: .notKnown, text: "Not known"))
            #expect(row.status == .notDecided)
        }
    }

    /// A place used all morning, and new for an agent at noon: the time is the first contact's, never the place's own
    /// first sighting, nor the start of the day for a connection that was open before it.
    @Test func `the time is the first contact's and not the place's`() throws {
        let place = try LedgerWords.address(42)
        let known = try Record(LedgerWords.claudeCode(), place).with {
            $0.firstSeen = -600
            $0.end = 3600
            $0.firstContact = try Record.contact(forActor: .known(true), forMac: .known(true))
        }
        #expect(try LedgerWords.row([known]).firstSeen.kind == .seenBefore)
        let new = try Record(Actors.agent(ActorID(), session: SessionID(), named: "Codex"), place).with {
            $0.firstSeen = 43200
            $0.end = 43201
            $0.firstContact = try Record.contact(forActor: .known(true), forMac: .known(false))
        }
        #expect(try LedgerWords.row([known, new]).firstSeen
            == FirstSeenField(kind: .new, text: "New today, 12:00\u{202F}PM"))
    }

    /// Over the days the ledger itself is held to: a row that says "New" gives the first sighting of a connection of
    /// the person's to that very place, begun in the day and recorded as a first contact, and no other row gives a
    /// time. The days are of seconds and the clock of minutes, so the time itself is compared, and then its words.
    @Test func `no row gives a time that is no recorded first contact's`() throws {
        var (new, others) = (0, 0)
        for seed in 0 ..< UInt64(DestinationLedgerPropertyTests.count) {
            let day = try GeneratedDay(seed: seed)
            let (start, inputs) = (Clock.at(day.start), day.calls.flatMap(\.self))
            var ledger = DestinationLedger(start: start, scope: .wholeDay, limits: day.limits)
            ledger.apply(inputs)
            for entry in ledger.day.entries {
                let field = FirstSeenField(entry, formatter: Self.formatter)
                guard field.kind == .new else {
                    others += 1
                    #expect(!field.text.contains { $0.isNumber }, "seed \(seed)")
                    continue
                }
                new += 1
                let contact = try #require(entry.kept?.firstContact)
                let time = try #require(Self.time(contact.forActor) ?? Self.time(contact.forMac))
                #expect(field.text == "New today, \(Self.formatter.clockTime(time))", "seed \(seed)")
                #expect(Self.recorded(inputs, at: entry.place, since: start).contains(time), "seed \(seed)")
            }
        }
        #expect(new > 0 && others > 0)
    }

    private static func time(_ contact: LedgerContact) -> Date? {
        guard case let .first(time) = contact else { return nil }
        return time
    }

    /// The first sightings of the person's connections to a place that a record says were first contacts, for the actor
    /// or for this Mac.
    private static func recorded(_ inputs: [BurstGrouper.Input], at place: LedgerPlace, since start: Date) -> [Date] {
        inputs.compactMap { input in
            guard case let .connection(record) = input, record.subject.account == .person,
                  record.firstSeen >= start, LedgerPlace(record.destination, account: .person) == place,
                  [record.firstContact.forActor, record.firstContact.forMac].contains(.known(true))
            else { return nil }
            return record.firstSeen
        }
    }
}
