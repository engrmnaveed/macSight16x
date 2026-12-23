// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightExplain
import SightNet
import SightPolicy
import Testing

/// The order of the destinations list, and which places show before "Show all".
struct LedgerFoldTests {
    static let context = LedgerWords.context

    static func fold(_ records: [Record], isOpen: Bool = false) throws -> LedgerFold {
        try LedgerFold(Ledgers.day(of: records), isOpen: isOpen, context: context)
    }

    /// The titles of some places' rows.
    static func titles(_ entries: [LedgerEntry]) -> [String] {
        entries.map { DestinationRow($0, context: context).title.sentence.text }
    }

    /// A connection to a service that carried `bytes`, passed by a scope unless a test says otherwise.
    static func service(
        _ name: String,
        _ category: CategoryKey,
        bytes: UInt64 = 1000,
        verdict: Verdict? = .pass,
        reason: ReasonCode? = .inScope
    ) throws -> Record {
        let destination = try LedgerWords.service(name.lowercased(), name, owner: nil, category: category)
        return try Record(LedgerWords.claudeCode(), destination).with {
            $0.bytes = Record.carrying(0, bytes)
            $0.verdict = verdict
            $0.reason = reason
        }
    }

    static func host(_ name: String, at time: Double, verdict: Verdict? = .pass) throws -> Record {
        try Record(LedgerWords.claudeCode(), Places.host(name)).with {
            $0.firstSeen = time
            $0.end = time + 1
            $0.verdict = verdict
            $0.reason = verdict == .pass ? .inScope : .never
        }
    }

    // MARK: The order

    @Test func `groups come in the page's order, and in each the most data first, one not known last`() throws {
        let records = try [
            Self.host("b.example", at: 30), Self.host("a.example", at: 40),
            Record(Actors.app("Slack"), .notKept), Record(LedgerWords.claudeCode(), Places.thisMac(5432)),
            Self.service("Cdn", .contentDelivery), Self.service("Small", .codeHosting, bytes: 10),
            Self.service("Unknown", .codeHosting).with { $0.bytes = .unknown(.notReported) },
            Self.service("Zero", .codeHosting, bytes: 0), Self.service("Large", .codeHosting, bytes: 9000),
            Self.service("Model", .modelProviders),
        ]
        for records in [records, records.reversed()] {
            #expect(try Self.titles(Self.fold(records).all) == [
                "Model", "Large", "Small", "Zero", "Unknown", "Cdn", "This Mac", "Not kept", "a.example", "b.example",
            ])
        }
    }

    @Test func `the unrecognized worth a look come first, each part newest first`() throws {
        let records = try [
            Self.host("calm-new.example", at: 90), Self.host("stopped-old.example", at: 10, verdict: .stop),
            Self.host("calm-old.example", at: 20), Self.host("stopped-new.example", at: 80, verdict: .stop),
            Record(Actors.otherAccount(), LedgerWords.address(77)).with {
                $0.firstSeen = 50
                $0.end = 51
            },
        ]
        #expect(try Self.titles(Self.fold(records).all) == [
            "stopped-new.example", "Another account on this Mac", "stopped-old.example", "calm-new.example",
            "calm-old.example",
        ])
    }

    // MARK: The fold

    @Test func `a short list has no footer`() throws {
        let fold = try Self.fold((0 ..< 12).map { try Self.host("h\($0).example", at: Double($0) + 1) })
        #expect(fold.shown == fold.all)
        #expect(fold.footer == nil && fold.showAll == nil)
        let empty = try Self.fold([])
        #expect(empty.all.isEmpty && empty.shown.isEmpty && empty.footer == nil)
    }

    /// The largest of each group before the second of any, and the calm hosts last.
    @Test func `the largest of each group shows first, then the second of each`() throws {
        let categories: [CategoryKey] = [.modelProviders, .codeHosting, .messaging]
        let records = try categories.flatMap { category in
            try (1 ... 5).map {
                try Self.service("\(category.rawValue)-\($0)", category, bytes: 6000 - UInt64($0) * 1000)
            }
        } + [Self.host("calm.example", at: 90)]
        let fold = try Self.fold(records)
        #expect(Self.titles(fold.shown) == categories.flatMap { category in
            (1 ... 4).map { "\(category.rawValue)-\($0)" }
        })
        #expect(fold.footer?.text == "4 more services, all in scope or allowed.")
        #expect(fold.showAll?.text == "Show all 16")
        // What shows is in the order of the whole list.
        #expect(fold.all.filter(fold.shown.contains) == fold.shown)
    }

    /// Whatever the group and however little it carried, a row worth a look is never behind "Show all".
    @Test(arguments: [Destination.ofBrowser, .notKept])
    func `every row worth a look shows, and those of what is not kept, even past twelve`(
        _ notKept: Destination
    ) throws {
        let calm = try (1 ... 20).map { try Self.service("Large-\($0)", .codeHosting, bytes: 1_000_000) }
        let small = try [
            Self.service("Noted", .codeHosting, bytes: 1, verdict: .note, reason: .inScopeNew),
            Record(Actors.app("app-a"), notKept).with { $0.verdict = .pass },
            Record(Actors.otherAccount(), LedgerWords.address(77)),
        ]
        let stopped = try (1 ... 13).map { try Self.host("stopped-\($0).example", at: Double($0), verdict: .stop) }
        let some = try Self.fold(calm + small)
        // Twelve of the person's own, and the other account's beside them.
        #expect(some.shown.count == 13)
        #expect(Set(Self.titles(some.shown)).isSuperset(of: ["Noted", "Not kept", "Another account on this Mac"]))
        #expect(some.footer?.text == "10 more services, all in scope or allowed.")
        let many = try Self.fold(calm + small + stopped)
        #expect(many.shown.count == 16)
        #expect(many.shown.allSatisfy { !Self.titles([$0])[0].hasPrefix("Large") })
        #expect(many.footer?.text == "20 more services, all in scope or allowed.")
    }

    // MARK: Another account's places

    /// `count` places of another account's, each first seen a second after the last, from `start` on.
    static func anotherAccounts(_ count: Int, from start: Double = 1000) throws -> [Record] {
        try (0 ..< count).map { number in
            let address = InternetAddress.ipv6(high: 0x2001_0DB8_0000_0000, low: UInt64(number))
            return try Record(Actors.otherAccount(), Places.address(address)).with {
                $0.firstSeen = start + Double(number)
                $0.end = $0.firstSeen + 1
            }
        }
    }

    /// However many there are and however new, the person's own list is the one they would have alone.
    @Test(arguments: [1, 3, 4, 11, 300])
    func `another account's places never take a row from the person's own`(_ count: Int) throws {
        let another = try Self.anotherAccounts(count)
        for services in [8, 40] {
            let own = try (1 ... services).map { try Self.service("Svc-\($0)", .codeHosting) }
                + [Record(Actors.app("Safari"), .ofBrowser).with { $0.verdict = .pass }]
            let alone = try Self.fold(own)
            let fold = try Self.fold(own + another)
            let shown = fold.shown.filter { $0.account == .person }
            #expect(Self.titles(shown) == Self.titles(alone.shown))
            #expect(shown.count == min(services + 1, LedgerFold.rows))
            // The newest of the other account's, three beside a full list.
            let others = fold.shown.filter { $0.account == .another }
            #expect(others == Array(fold.all.filter { $0.account == .another }.prefix(3)))
            #expect(others.map(\.firstSeen) == another.suffix(3).reversed().map { Clock.at($0.firstSeen) })
            if services == 8 {
                #expect(fold.footer?.text == (count > 3 ? "\(count - 3) more \(count == 4 ? "place" : "places")."
                        : nil))
            }
        }
    }

    @Test func `another account's places fill the rows the person's own leave free`() throws {
        let own = try [Self.service("Svc", .codeHosting)]
        #expect(try Self.fold(own + Self.anotherAccounts(11)).footer == nil)
        let more = try Self.fold(own + Self.anotherAccounts(13))
        #expect(more.shown.count == LedgerFold.rows)
        #expect(more.footer?.text == "2 more places.")
    }

    /// The day's sentence counts the person's own places as services, or as addresses where none has a name, and
    /// another account's in neither. So a count with another account's in it says "places", and says of the rest what
    /// it says of any; and without them the two count the same.
    @Test func `the footer calls services only what the day's sentence counts`() throws {
        let own = try (0 ..< 40).map { try Self.host("own-\($0).example", at: Double($0) + 1) }
        let stopped = try Self.hosts("stopped", 130) { try Self.host($0, at: 100 + $1, verdict: .stop) }
        let addresses = try (0 ..< 40).map { number in
            let address = InternetAddress.ipv6(high: 0x2001_0DB8_0000_0001, low: UInt64(number))
            return try Record(LedgerWords.claudeCode(), Places.address(address)).with { $0.verdict = .pass }
        }
        let another = try Self.anotherAccounts(20)
        for (own, alone, beside) in [
            (own, "28 more services, all in scope or allowed.", "45 more places."),
            (addresses, "28 more addresses, all in scope or allowed.", "45 more places."),
            (own + stopped, "70 more services, 30 stopped.", "87 more places, 30 stopped."),
        ] {
            #expect(try Self.fold(own).footer?.text == alone)
            #expect(try Self.fold(own + another).footer?.text == beside)
        }
    }

    // MARK: A flood

    static func waiting(_ name: String, at time: Double) throws -> Record {
        try host(name, at: time).open(at: time + 1).with {
            $0.verdict = .hold
            $0.reason = nil
            $0.hold = HoldFacts(id: HoldID(), attempted: .known(1), outcome: .waiting)
        }
    }

    static func hosts(_ name: String, _ count: Int, _ make: (String, Double) throws -> Record) rethrows -> [Record] {
        try (1 ... count).map { try make("\(name)-\($0).example", Double($0)) }
    }

    /// Past a hundred worth a look, the newest show, and what is behind "Show all" is not called calm.
    @Test func `a flood of stopped places shows the newest hundred, and says how many more were stopped`() throws {
        let fold = try Self.fold(Self.hosts("stopped", 130) { try Self.host($0, at: $1, verdict: .stop) })
        #expect(fold.shown.count == LedgerFold.rowsWorthALook)
        #expect(Self.titles(fold.shown).first == "stopped-130.example")
        #expect(Self.titles(fold.shown).last == "stopped-31.example")
        #expect(fold.footer?.text == "30 more services, 30 stopped.")
        #expect(fold.showAll?.text == "Show all 130")
    }

    /// A place's first sighting says nothing of when it was held, so a hold on one known since the morning shows too.
    @Test func `under a flood of notes, what waits and what was stopped still show`() throws {
        let notes = try Self.hosts("noted", 120) { try Self.host($0, at: 1000 + $1, verdict: .note) }
        let known = "known.example"
        let few = try [
            Self.host("stopped.example", at: 1, verdict: .stop), Self.host(known, at: 2), Self.waiting(known, at: 5000),
        ]
        let fold = try Self.fold(notes + few)
        #expect(Set(Self.titles(fold.shown)).isSuperset(of: ["stopped.example", known]))
        #expect(fold.shown.count == LedgerFold.rowsWorthALook)
        #expect(fold.footer?.text == "22 more services.")
    }

    /// The footer says so when even a hold or a stop is behind "Show all", in the words of a row's status.
    @Test func `a hidden hold or stop is said beside Show all`() throws {
        let waiting = try Self.hosts("held", 103) { try Self.waiting($0, at: $1) }
        let stopped = try Self.hosts("stopped", 5) { try Self.host($0, at: 1000 + $1, verdict: .stop) }
        let held = try Self.fold(waiting)
        #expect(held.footer?.text == "3 more services, 3 held.")
        let both = try Self.fold(waiting + stopped)
        #expect(both.shown.allSatisfy { VerdictWord($0) == .held })
        #expect(both.footer?.text == "8 more services, 3 held and 5 stopped.")
        // A place with a hold that waits and a stop reads Stopped: it shows before the holds alone, and where it is
        // hidden it is counted as both.
        let mixed = try Self.hosts("mixed", 101) { try Self.waiting($0, at: $1) }
            + Self.hosts("mixed", 101) { try Self.host($0, at: $1, verdict: .stop) }
        let hidden = try Self.fold(mixed + waiting)
        #expect(hidden.shown.allSatisfy { VerdictWord($0) == .stopped })
        #expect(hidden.footer?.text == "104 more services, 104 held and 1 stopped.")
    }

    // MARK: The footer's words

    struct Footer: Sendable, CustomTestStringConvertible {
        let hidden: Int
        let isAddresses: Bool
        let verdict: Verdict?
        let text: String

        var testDescription: String {
            text
        }
    }

    static let footers = [
        Footer(hidden: 1, isAddresses: false, verdict: .pass, text: "1 more service, in scope or allowed."),
        Footer(hidden: 2, isAddresses: false, verdict: .pass, text: "2 more services, all in scope or allowed."),
        Footer(hidden: 1, isAddresses: true, verdict: .pass, text: "1 more address, in scope or allowed."),
        Footer(hidden: 2, isAddresses: true, verdict: .pass, text: "2 more addresses, all in scope or allowed."),
        // With no filter nothing was decided, so nothing is said to be allowed.
        Footer(hidden: 1, isAddresses: false, verdict: nil, text: "1 more service."),
        Footer(hidden: 2, isAddresses: false, verdict: nil, text: "2 more services."),
        Footer(hidden: 1, isAddresses: true, verdict: nil, text: "1 more address."),
        Footer(hidden: 1200, isAddresses: true, verdict: nil, text: "1,200 more addresses."),
    ]

    @Test(arguments: footers)
    func `the footer says allowed only when the policy passed every hidden place`(_ footer: Footer) throws {
        let records = try (0 ..< LedgerFold.rows + footer.hidden).map { number in
            let destination = try footer.isAddresses
                ? Places.address(.ipv6(high: 0x2001_0DB8_0000_0000, low: UInt64(number)))
                : Places.host("h\(number).example")
            return try Record(LedgerWords.claudeCode(), destination).with {
                $0.verdict = footer.verdict
                $0.reason = footer.verdict == nil ? nil : .noScope
            }
        }
        #expect(try Self.fold(records).footer?.text == footer.text)
    }
}
