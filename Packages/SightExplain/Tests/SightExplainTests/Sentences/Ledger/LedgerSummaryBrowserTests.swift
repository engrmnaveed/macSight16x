// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightExplain
import SightPolicy
import Testing

/// A program found to be a browser only after addresses of it were seen, on a day of addresses alone. Its places
/// "aren't counted", says the page (`../decisions.md` #98), so no number on it may have one, whenever it was seen.
struct LedgerSummaryBrowserTests {
    typealias Sampled = LedgerSummarySampledTests

    struct Case: Sendable, CustomTestStringConvertible {
        let testDescription: String
        /// The last number of each address the browser was seen at before it was found to be one, and Mail's.
        let browser: ClosedRange<UInt8>
        var mail: ClosedRange<UInt8>?
        var limits = DestinationLedger.Limits.standard
        /// The day's sentence before the browser was found to be one, and after.
        let before: String
        let after: String?
        /// The note on the names of the addresses counted.
        let names: [String]
    }

    static func saw(_ addresses: String) -> String {
        "Sight saw this Mac connected to \(addresses) today."
    }

    static let cases = [
        Case(
            testDescription: "one it shares still counts, by the other program", browser: 1 ... 4, mail: 4 ... 5,
            before: saw("5 different addresses"), after: saw("2 different addresses"), names: [Sampled.noNames]
        ),
        Case(
            testDescription: "one is left", browser: 1 ... 4, mail: 4 ... 4,
            before: saw("4 different addresses"), after: saw("1 address"), names: [Sampled.noName]
        ),
        Case(
            testDescription: "there is none but its own", browser: 1 ... 4,
            before: saw("4 different addresses"), after: nil, names: []
        ),
        // Whose the places past those listed were is not known, so they may be the browser's.
        Case(
            testDescription: "more than are listed", browser: 1 ... 1, mail: 1 ... 5, limits: Ledgers.limits(places: 2),
            before: saw("at least 5 different addresses"), after: saw("at least 2 different addresses"),
            names: [Sampled.noNames]
        ),
    ]

    @Test(arguments: cases)
    func `the day's sentence counts no address that only a browser was seen at`(_ row: Case) throws {
        let (browser, mail) = try (Actors.app("late"), Actors.app("Mail"))
        let seen = try row.browser.map { try Sampled.record(browser, LedgerWords.address($0, .notCovered)) }
            + (row.mail.map(Array.init) ?? []).map { try Sampled.record(mail, LedgerWords.address($0, .notCovered)) }
        let looked = try Sampled.lookedAllDay()
        let before = try LedgerWords.summary(seen, and: [looked], limits: row.limits)
        #expect(before.headline?.text == row.before)
        let found = Sampled.record(browser, .ofBrowser, at: 12000)
        for records in [seen + [found], [found] + seen] {
            let after = try LedgerWords.summary(records, and: [looked], limits: row.limits)
            #expect(after.headline?.text == row.after)
            #expect(after.notes.map(\.text) == [Sampled.looks] + row.names + [Sampled.noAmounts, Sampled.browsers])
        }
    }

    /// The day's sentence counts what the agent's row lists, and the note says what Sight does not keep.
    @Test func `the addresses of an agent's other sessions count beside one treated as a browser`() throws {
        let actor = ActorID()
        let (session, other) = try (
            Actors.agent(actor, session: SessionID()), Actors.agent(actor, session: SessionID())
        )
        let records = try (1 ... 2).map { try Sampled.record(other, LedgerWords.address($0, .notCovered)) }
            + [Sampled.record(session, .ofBrowsersSession, at: 12000)]
        let summary = try LedgerWords.summary(records, and: [Sampled.lookedAllDay()])
        #expect(summary.headline?.text == Self.saw("2 different addresses"))
        #expect(summary.notes.map(\.text) == [
            Sampled.looks, Sampled.noNames, Sampled.noAmounts, Sampled.browsers,
        ])
    }

    /// Of an address with more users than are named, all that is known is that a browser was one of them. It is left
    /// out, and the count is then the least there may be.
    @Test func `an address with a browser and a program that is not named makes the count at least`() throws {
        let apps = try [Actors.app("app-a"), Actors.app("app-b")].sorted {
            $0.ledgerOrderBytes.lexicographicallyPrecedes($1.ledgerOrderBytes)
        }
        // The first by identifier is the one a place names.
        let records = try [
            Sampled.record(apps[0], LedgerWords.address(1, .notCovered)),
            Sampled.record(apps[1], LedgerWords.address(1, .notCovered)),
            Sampled.record(apps[1], LedgerWords.address(2, .notCovered)),
            Sampled.record(apps[0], .ofBrowser),
        ]
        let summary = try LedgerWords.summary(records, limits: Ledgers.limits(users: 1))
        #expect(summary.headline?.text == Self.saw("at least 1 address"))
    }

    @Test func `an address that only a browser was seen at is not counted as stopped`() throws {
        let (browser, mail) = try (Actors.app("late"), Actors.app("Mail"))
        func stopped(_ subject: Subject, _ address: UInt8) throws -> Record {
            try Sampled.record(subject, LedgerWords.address(address, .notCovered)).with { $0.verdict = .stop }
        }
        let records = try [stopped(browser, 1), stopped(mail, 2)]
        let found = Sampled.record(browser, .ofBrowser)
        #expect(try LedgerWords.summary(records).stopped?.text
            == "At least 2 addresses Sight doesn't recognize were stopped.")
        #expect(try LedgerWords.summary(records + [found]).stopped?.text
            == "At least 1 address Sight doesn't recognize was stopped.")
    }

    /// Nothing says whose they were, so with a browser about they are not counted: the line about apps that are not
    /// listed still stands (`LedgerByProgram.programsNotListed()`), and the day's sentence says "at least".
    @Test func `the places past those listed are not counted beside a browser`() throws {
        let mail = try Actors.app("Mail")
        let records = try Sampled.addresses(5, by: mail)
        func lines(_ records: [Record]) throws -> [String] {
            try Ledgers.day(of: records, limits: Ledgers.limits(places: 2))
                .placesNotListed(byProgram: true, context: LedgerWords.context).map(\.text)
        }
        #expect(try lines(records) == ["And at least 3 more places, not listed here."])
        #expect(try lines(records + [Sampled.record(Actors.app("Safari"), .ofBrowser)]).isEmpty)
    }

    /// A day that has names is shown by place, where each of these has its row with the browser as its user, until the
    /// store clears it. So its sentence counts what its rows show.
    @Test func `a day by place counts the places its rows show`() throws {
        let browser = try Actors.app("late")
        let records = try [
            Record(browser, Places.service("svc-a")), Record(browser, Places.service("svc-b")),
            Record(browser, .ofBrowser),
        ]
        #expect(try LedgerWords.summary(records).headline?.text == "Sight saw this Mac talk to 2 services today.")
    }
}
