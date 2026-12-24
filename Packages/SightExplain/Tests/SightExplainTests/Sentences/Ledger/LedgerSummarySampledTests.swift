// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightExplain
import SightNet
import SightPolicy
import Testing

/// The day's sentences on a day that only the sampling provider saw: addresses with no names, no amounts, and a look
/// every few seconds. What the source covers decides what they count and say, never the rows of the day.
struct LedgerSummarySampledTests {
    static let looks = "Sight looks every 5 seconds, so short connections can be missed."
    static let noNames = "Sight can't see lookups on this Mac, so it has no names for these addresses."
    static let noName = "Sight can't see lookups on this Mac, so it has no name for this address."
    static let noAmounts = "Sight can't see yet how much each app sends or receives."
    static let browsers = "Sight doesn't keep where browsers connect, so those places aren't counted."

    /// What the sampling provider covers, as its connections carry it.
    static let coverage = ProviderCapabilities.sampling.coverage

    /// A connection as that provider tells of it: seen at looks, with no name and no count.
    static func record(_ subject: Subject, _ destination: Destination, at time: Double = 11000) -> Record {
        Record(subject, destination).with {
            ($0.firstSeen, $0.firstSeenIsStart, $0.end, $0.endIsExact) = (time, false, time + 40, false)
            ($0.bytes, $0.coverage) = (.unknown(.notCovered), coverage)
            $0.interval = ProviderCapabilities.sampling.interval
        }
    }

    static func addresses(_ count: Int, by subject: Subject) throws -> [Record] {
        try (0 ..< count).map { try record(subject, LedgerWords.address(UInt8($0 + 1), .notCovered)) }
    }

    static func ports(_ count: Int, by subject: Subject) -> [Record] {
        (0 ..< count).map { record(subject, Places.thisMac(UInt16(5000 + $0))) }
    }

    /// The provider looks from midnight on.
    static func lookedAllDay() throws -> BurstGrouper.Input {
        try .lookedOnly(Marks.looks(0, nil))
    }

    struct Case: Sendable, CustomTestStringConvertible {
        let testDescription: String
        var addresses = 0
        var ports = 0
        var hasBrowser = false
        var limits = DestinationLedger.Limits.standard
        let headline: String?
        let notes: [String]
    }

    static let cases = [
        Case(
            testDescription: "addresses, this Mac's ports and a browser",
            addresses: 214, ports: 14, hasBrowser: true,
            headline: "Sight saw this Mac talk to 214 addresses today.",
            notes: [looks, noNames, noAmounts, browsers]
        ),
        Case(
            testDescription: "addresses alone",
            addresses: 3,
            headline: "Sight saw this Mac talk to 3 addresses today.",
            notes: [looks, noNames, noAmounts]
        ),
        Case(
            testDescription: "one address beside this Mac's ports",
            addresses: 1, ports: 2,
            headline: "Sight saw this Mac talk to 1 address today.",
            notes: [looks, noName, noAmounts]
        ),
        Case(testDescription: "this Mac's ports alone", ports: 2, headline: nil, notes: [looks, noAmounts]),
        Case(testDescription: "a browser alone", hasBrowser: true, headline: nil, notes: [looks, noAmounts, browsers]),
        Case(
            testDescription: "more of both than are listed",
            addresses: 5, ports: 9, limits: Ledgers.limits(places: 2, thisMacPorts: 3),
            headline: "Sight saw this Mac talk to at least 5 addresses today.",
            notes: [looks, noNames, noAmounts]
        ),
        // Every address is listed, so the ports past those listed say nothing of how many addresses there are.
        Case(
            testDescription: "more of this Mac's ports than are listed, beside a few addresses",
            addresses: 5, ports: 9, limits: Ledgers.limits(thisMacPorts: 3),
            headline: "Sight saw this Mac talk to 5 addresses today.",
            notes: [looks, noNames, noAmounts]
        ),
        Case(
            testDescription: "more of this Mac's ports than are listed, and no address",
            ports: 9, limits: Ledgers.limits(thisMacPorts: 3),
            headline: nil,
            notes: [looks, noAmounts]
        ),
    ]

    @Test(arguments: cases)
    func `a sampled day counts its addresses, and says once what it cannot see`(_ row: Case) throws {
        let agent = try LedgerWords.claudeCode()
        var records = try Self.addresses(row.addresses, by: agent) + Self.ports(row.ports, by: agent)
        if row.hasBrowser {
            try records.append(Self.record(Actors.app("Safari"), .ofBrowser))
        }
        let summary = try LedgerWords.summary(
            records, and: [Self.lookedAllDay()], limits: row.limits, source: .sampled
        )
        #expect(summary.headline?.text == row.headline)
        #expect(summary.notes.map(\.text) == row.notes)
        #expect(summary.stopped == nil && summary.closing == nil)
    }

    /// Erasing the activity changes since when the sentence speaks, and nothing of what it counts.
    @Test func `a sampled day that began at an erase counts the same`() throws {
        let agent = try LedgerWords.claudeCode()
        let summary = try LedgerWords.summarySinceErase(
            at: 7200, Self.addresses(2, by: agent) + Self.ports(3, by: agent), and: [Self.lookedAllDay()]
        )
        #expect(summary.headline?.text == "Sight has seen this Mac talk to 2 addresses since 2:00\u{202F}AM.")
        #expect(summary.notes.dropFirst().map(\.text) == [Self.looks, Self.noNames, Self.noAmounts])
    }

    /// Nothing was seen, so there is no address to have no name for, and no app whose amount is missing.
    @Test func `a sampled day with nothing in it says only that Sight looks`() throws {
        let summary = try LedgerWords.summary([], and: [Self.lookedAllDay()], source: .sampled)
        #expect(summary.headline?.text == "Sight has seen nothing go online today.")
        #expect(summary.notes.map(\.text) == [Self.looks])
    }

    /// A day that had names for a part of it is a day of services, this Mac's ports among them, and neither line
    /// would be true of the rest.
    @Test func `one connection with a name and an amount makes the day one of services`() throws {
        let agent = try LedgerWords.claudeCode()
        let named = try Record(agent, Places.service("svc-a"))
        let summary = try LedgerWords.summary(
            Self.addresses(2, by: agent) + Self.ports(3, by: agent) + [named], and: [Self.lookedAllDay()]
        )
        #expect(summary.headline?.text == "Sight saw this Mac talk to 6 services today.")
        #expect(summary.notes.map(\.text) == [Self.looks])
    }

    /// The two facts are apart: a source can have one without the other.
    @Test func `names and amounts are each said by what the source covers of them`() throws {
        let agent = try LedgerWords.claudeCode()
        let whole = try (1 ... 2).map { try Record(agent, LedgerWords.address($0, .notCovered)) }
        let noNames = whole.map { record in record.with { $0.coverage = Record.coverage(names: .unavailable) } }
        #expect(try LedgerWords.summary(noNames).notes.map(\.text) == [Self.noNames])
        let noAmounts = whole.map { record in
            record.with { ($0.bytes, $0.coverage) = (.unknown(.notCovered), Record.coverage(bytes: .unavailable)) }
        }
        #expect(try LedgerWords.summary(noAmounts).notes.map(\.text) == [Self.noAmounts])
    }
}
