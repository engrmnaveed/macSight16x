// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import SightPolicy
import Testing

/// A place's row in the destinations list (B9): where it is, how much moved, when it was first seen and what was
/// decided. `DemoLedgerWordsTests` in `SightDemo` holds the sample day's rows.
struct DestinationRowTests {
    static let context = LedgerWords.context

    static func row(_ destination: Destination, _ change: (inout Record) throws -> Void = { _ in }) throws
        -> DestinationRow
    {
        try LedgerWords.row([Record(LedgerWords.claudeCode(), destination).with(change)])
    }

    // MARK: Where it is

    @Test func `a service is titled by its name, with its owner beside it`() throws {
        let row = try Self.row(LedgerWords.service("github", "GitHub", owner: "GitHub, Inc.", category: .codeHosting))
        #expect(row.group == .codeHosting && row.group.title == "Code hosting")
        #expect(row.service() == "GitHub / GitHub, Inc.")
        #expect(row.title.content == .words && row.detail?.content == .words)
        // Both come from the knowledge base, and are never quoted as an observed name is.
        #expect(row.title.sentence.reading().names.map(\.origin) == [.dataFile])
        #expect(row.detail?.sentence.reading().names.map(\.origin) == [.dataFile])
    }

    @Test func `a service with no known owner says so, and one whose owner is not given says nothing`() throws {
        let unknown = try Self.row(LedgerWords.service("x", "Service X", owner: nil, category: .analytics))
        #expect(unknown.service() == "Service X / Owner not known")
        let known = try Self.row(Destination(
            naming: .service(
                ServiceKey("x"),
                name: ServiceName(validated: ObservedString("Service X")),
                host: .unknown(.notReported)
            ),
            claim: nil,
            category: .analytics,
            ownerKnown: true
        ))
        #expect(known.service() == "Service X")
        #expect(known.detail == nil)
    }

    @Test func `a host Sight does not recognize is titled by itself`() throws {
        let row = try Self.row(Places.host("files.drop.example", claim: "github.com"))
        #expect(row.group == .unrecognized)
        #expect(row.title.content == .host)
        #expect(row.service() == "files.drop.example / An address Sight doesn't recognize. Owner not known.")
    }

    @Test func `a long host is cut from the left, never inside its registrable domain`() throws {
        let row = try Self.row(Places.host("github.com.a-very-long-label-that-goes-on-and-on.evil.example"))
        #expect(row.title.sentence.text == "\u{2026}evil.example")
    }

    @Test func `an address is titled by itself, and says whether names are visible at all`() throws {
        let hidden = try Self.row(LedgerWords.address(42))
        #expect(hidden.title.content == .address)
        #expect(hidden.service() == "203.0.113.42 / An address Sight doesn't recognize. It has no name.")
        let notCovered = try Self.row(LedgerWords.address(42, .notCovered)) {
            $0.coverage = Record.coverage(names: .unavailable)
        }
        #expect(notCovered.service() == "203.0.113.42 / Not named yet")
    }

    @Test func `this Mac reads as this Mac, with what listens there when that is known`() throws {
        let plain = try Self.row(Places.thisMac(5432))
        #expect(plain.group == .thisMac && plain.group.title == "This Mac")
        #expect(plain.service() == "This Mac / this Mac only")
        let named = try Self.row(Destination(
            naming: .thisMac(name: ServiceName(validated: ObservedString("Postgres")), port: .known(5432)),
            claim: nil,
            category: nil,
            ownerKnown: false
        ))
        #expect(named.service() == "This Mac / Postgres")
    }

    /// Decision 98: nothing says where a browser was, or that it was somewhere new.
    @Test func `what a browser reached reads Not kept, even when the policy noted it`() throws {
        let row = try LedgerWords.row([Record(Actors.app("Safari"), .ofBrowser).with { $0.verdict = .note }])
        #expect(row.group == .browsers && row.group.title == "Browsers")
        #expect(row.service() == "Not kept / Sight doesn't keep what browsers are connected to.")
        #expect(row.firstSeen == FirstSeenField(kind: .notKept, text: "Not kept"))
        #expect(row.status == .noted)
        #expect(row.data.text == "300 bytes")
        #expect(try DestinationRow.lines(
            LedgerWords.entry([Record(Actors.app("Safari"), .ofBrowser)]),
            context: Self.context
        ).isEmpty)
    }

    /// An app that could not be told from a browser in time, or a program that an agent's session was found to have run
    /// only later: neither is known to be a browser, and no word of the row says that one connected.
    @Test func `what is not kept of any other program is in a group of its own, which names no browser`() throws {
        for subject in try [Actors.app("Slack"), LedgerWords.claudeCode()] {
            let row = try LedgerWords.row([Record(subject, .notKept)])
            #expect(row.group == .notKept && row.group.title == "Not kept")
            #expect(row.service() == "Not kept / Sight couldn't keep what this was connected to.")
            #expect(row.firstSeen == FirstSeenField(kind: .notKept, text: "Not kept"))
            #expect(row.data.text == "300 bytes")
        }
    }

    /// Decision 62 a: another account's place shows its address alone, whatever the person's programs know of it.
    @Test func `another account's place names no site and no program`() throws {
        let row = try LedgerWords.row([Record(Actors.otherAccount(), LedgerWords.address(77))])
        #expect(row.group == .unrecognized)
        #expect(row.service() == "Another account on this Mac / 203.0.113.77")
        #expect(row.detail?.content == .address)
        #expect(row.users.named.isEmpty && row.users.hasOthers)
        #expect(row.users.text.text == "Not known")
        let entry = try LedgerWords.entry([Record(Actors.otherAccount(), LedgerWords.address(77))])
        #expect(DestinationRow.lines(entry, context: Self.context).map(\.host) == [nil])
        for destination in [Destination.notKept, .ofBrowser, .ofWebView] {
            let notKept = try LedgerWords.row([Record(Actors.otherAccount(), destination)])
            #expect(notKept.group == .unrecognized)
            #expect(notKept.service() == "Another account on this Mac / Not kept")
        }
    }

    @Test func `every category of the knowledge base has a group of its own, in the guide's order`() throws {
        let groups = try CategoryKey.known.map { category in
            try Self.row(LedgerWords.service("x", "X", owner: nil, category: category)).group
        }
        #expect(groups == [
            .modelProviders, .codeHosting, .packageRegistries, .documentation, .messaging, .analytics,
            .contentDelivery,
        ])
        #expect(LedgerGroup.allCases.filter(groups.contains) == groups)
        let later = try Self.row(LedgerWords.service("x", "X", owner: nil, category: CategoryKey("file-drop")))
        #expect(later.group == .otherServices)
    }

    // MARK: How much

    struct Amount: Sendable, CustomTestStringConvertible {
        let testDescription: String
        let bytes: Observed<ByteCounts>
        var isOpen = false
        var hasGap = false
        /// What a service's row says, and an unrecognized place's.
        let service: String
        let place: String
        let kinds: [LedgerAmountCell.Kind]
    }

    static let amounts = [
        Amount(
            testDescription: "both directions known", bytes: Record.carrying(120_000, 1_000_000),
            service: "1.1 MB", place: "120 KB sent", kinds: [.exact, .exact]
        ),
        Amount(
            testDescription: "nothing sent", bytes: Record.carrying(0, 5000),
            service: "5.0 KB", place: "Nothing sent", kinds: [.exact, .nothingSent]
        ),
        Amount(
            testDescription: "nothing sent so far", bytes: Record.carrying(0, 0), isOpen: true,
            service: "0 bytes", place: "Nothing sent yet", kinds: [.exact, .nothingSent]
        ),
        Amount(
            testDescription: "something may have been missed", bytes: Record.carrying(120_000, 1_000_000), hasGap: true,
            service: "At least 1.1 MB", place: "At least 120 KB sent", kinds: [.atLeast, .atLeast]
        ),
        Amount(
            testDescription: "nothing sent, and something may have been missed", bytes: Record.carrying(0, 5000),
            hasGap: true, service: "At least 5.0 KB", place: "Not known", kinds: [.atLeast, .notKnown]
        ),
        Amount(
            testDescription: "not reported", bytes: .unknown(.notReported),
            service: "Not known", place: "Not known", kinds: [.notKnown, .notKnown]
        ),
        Amount(
            testDescription: "more than the formatter can show", bytes: Record.carrying(.max, 0),
            service: "Not known", place: "Not known", kinds: [.notKnown, .notKnown]
        ),
    ]

    @Test(arguments: amounts)
    func `an amount is said as far as it is known, and what was sent is said to be`(_ amount: Amount) throws {
        let service = try LedgerWords.service("x", "X", owner: nil, category: .analytics)
        let others = try amount.hasGap ? [LedgerWords.gap(100, 200)] : []
        let cells = try [service, Places.host("files.drop.example")].map { destination in
            var record = try Record(LedgerWords.claudeCode(), destination).with { $0.bytes = amount.bytes }
            if amount.isOpen {
                record = record.open(at: 20)
            }
            return try LedgerWords.row([record], and: others).data
        }
        #expect(cells.map(\.text) == [amount.service, amount.place])
        #expect(cells.map(\.kind) == amount.kinds)
    }

    // MARK: When

    struct Contact: Sendable, CustomTestStringConvertible {
        let testDescription: String
        let forActor: Observed<Bool>
        let forMac: Observed<Bool>
        let kind: FirstSeenField.Kind
        let text: String
    }

    /// The clock of `Formats.formatter` writes a narrow space before the day period.
    static let contacts = [
        Contact(
            testDescription: "new for the actor and the Mac", forActor: .known(true), forMac: .known(true),
            kind: .new, text: "New today, 12:02\u{202F}AM"
        ),
        Contact(
            testDescription: "new for the actor alone", forActor: .known(true), forMac: .known(false),
            kind: .new, text: "New today, 12:02\u{202F}AM"
        ),
        Contact(
            testDescription: "new for the Mac, the actor's not known", forActor: .unknown(.notReported),
            forMac: .known(true), kind: .new, text: "New today, 12:02\u{202F}AM"
        ),
        Contact(
            testDescription: "not new", forActor: .known(false), forMac: .known(false),
            kind: .seenBefore, text: "Seen before"
        ),
        Contact(
            testDescription: "the Mac had reached it, the actor's not known", forActor: .unknown(.notReported),
            forMac: .known(false), kind: .seenBefore, text: "Seen before"
        ),
        Contact(
            testDescription: "not known", forActor: .unknown(.notReported), forMac: .unknown(.notReported),
            kind: .notKnown, text: "Not known"
        ),
    ]

    @Test(arguments: contacts)
    func `first seen says today's time, or before, or that it is not known`(_ contact: Contact) throws {
        let row = try Self.row(LedgerWords.address(42)) {
            $0.firstSeen = 120
            $0.end = 130
            $0.firstContact = try Record.contact(forActor: contact.forActor, forMac: contact.forMac)
        }
        #expect(row.firstSeen == FirstSeenField(kind: contact.kind, text: contact.text))
    }

    @Test func `printing a row shows none of its words`() throws {
        let row = try Self.row(Places.host("files.drop.example"))
        #expect("\(row)" == "<destination row>")
        #expect(String(reflecting: row) == "<destination row>")
        var dumped = ""
        dump(row, to: &dumped)
        #expect(!dumped.contains("drop"))
    }
}
