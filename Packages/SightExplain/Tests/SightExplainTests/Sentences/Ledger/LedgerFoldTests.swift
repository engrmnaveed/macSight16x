// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightExplain
import SightNet
import SightPolicy
import Testing

/// The order of the destinations list, and which places show before "Show all".
struct LedgerFoldTests {
    static let context = LedgerWords.context

    static func fold(_ records: [Record], limits: DestinationLedger.Limits = .standard) throws -> LedgerFold {
        try LedgerFold(Ledgers.day(of: records, limits: limits), context: context)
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
            Record(Actors.app("Safari"), .notKept), Record(LedgerWords.claudeCode(), Places.thisMac(5432)),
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
    @Test func `every row worth a look shows, and the browsers' row, even past twelve`() throws {
        let calm = try (1 ... 20).map { try Self.service("Large-\($0)", .codeHosting, bytes: 1_000_000) }
        let small = try [
            Self.service("Noted", .codeHosting, bytes: 1, verdict: .note, reason: .inScopeNew),
            Record(Actors.app("Safari"), .notKept).with { $0.verdict = .pass },
            Record(Actors.otherAccount(), LedgerWords.address(77)),
        ]
        let stopped = try (1 ... 13).map { try Self.host("stopped-\($0).example", at: Double($0), verdict: .stop) }
        let some = try Self.fold(calm + small)
        #expect(some.shown.count == 12)
        #expect(Set(Self.titles(some.shown)).isSuperset(of: ["Noted", "Not kept", "Another account on this Mac"]))
        #expect(some.footer?.text == "11 more services, all in scope or allowed.")
        let many = try Self.fold(calm + small + stopped)
        #expect(many.shown.count == 16)
        #expect(many.shown.allSatisfy { !Self.titles([$0])[0].hasPrefix("Large") })
        #expect(many.footer?.text == "20 more services, all in scope or allowed.")
    }

    /// Past a hundred worth a look, the newest show, and what is behind "Show all" is not called calm.
    @Test func `a flood of stopped places shows the newest hundred`() throws {
        let fold = try Self.fold((1 ... 130).map {
            try Self.host("stopped-\($0).example", at: Double($0), verdict: .stop)
        })
        #expect(fold.shown.count == LedgerFold.rowsWorthALook)
        #expect(Self.titles(fold.shown).first == "stopped-130.example")
        #expect(Self.titles(fold.shown).last == "stopped-31.example")
        #expect(fold.footer?.text == "30 more services.")
        #expect(fold.showAll?.text == "Show all 130")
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
