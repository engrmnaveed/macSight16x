// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import SightPolicy
import Testing

/// The order of a session's ledger, which of its places start out of sight, and the line that stands for those.
struct SessionFoldTests {
    static func fold(_ records: [Record], knowing knowledge: DayKnowledge = .everything) throws -> SessionFold {
        try SessionFold(Sessions.day(records), knowing: knowledge, context: Sessions.context)
    }

    static func titles(_ entries: [LedgerEntry]) -> [String] {
        entries.map { SessionPlaceRow($0, context: Sessions.context).title.sentence.text }
    }

    static func decided(_ record: Record, _ verdict: Verdict?, _ reason: ReasonCode?) -> Record {
        record.with {
            $0.verdict = verdict
            $0.reason = reason
        }
    }

    // MARK: The order

    @Test func `groups come in the ledger's order, and in each the most data first, one not known last`() throws {
        let records = try [
            Sessions.record(Places.host("small.example"), sent: 10, received: 90000),
            Sessions.record(Places.host("large.example"), sent: 5000),
            Sessions.record(.notKept),
            Sessions.record(Places.thisMac(5432)),
            Sessions.record(LedgerWords.service("cdn", "Cdn", owner: nil, category: .contentDelivery)),
            Sessions.service("Small", received: 10),
            Sessions.service("Unknown").with { $0.bytes = .unknown(.notReported) },
            Sessions.service("Large", received: 9000),
            Sessions.record(LedgerWords.service("model", "Model", owner: nil, category: .modelProviders)),
        ]
        for records in [records, records.reversed()] {
            #expect(try Self.titles(Self.fold(records).all) == [
                "Model", "Large", "Small", "Unknown", "Cdn", "This Mac", "Not kept", "large.example", "small.example",
            ])
        }
    }

    /// So that no row moves when another connection of the same size comes: the order is the place's own, and not when
    /// it was first reached.
    @Test func `places that carried the same are in one order, whichever was reached first`() throws {
        for names in [["B", "C", "A"], ["C", "A", "B"], ["A", "B", "C"]] {
            let records = try names.enumerated().map { number, name in
                try Sessions.service(name).with { $0.firstSeen = Double(number) }
            }
            #expect(try Self.titles(Self.fold(records).all) == ["A", "B", "C"])
        }
    }

    /// Where no source counts data nothing else tells a busy place from a quiet one, in the list or in the fold.
    @Test func `of places with no amount the one with the most connections comes first`() throws {
        let few = try (1 ... 9).flatMap { try Self.seen(LedgerWords.address(UInt8($0), .notCovered), 1) }
        let many = try Self.seen(LedgerWords.address(20, .notCovered), 3)
            + Self.seen(LedgerWords.address(21, .notCovered), 5)
        let fold = try Self.fold(few + many)
        #expect(Self.titles(fold.all).prefix(3) == ["203.0.113.21", "203.0.113.20", "203.0.113.1"])
        #expect(fold.shown.count == 8 && fold.line?.text == "3 more.")
        #expect(Self.titles(fold.shown).prefix(2) == ["203.0.113.21", "203.0.113.20"])
    }

    /// So many connections to a place, each seen at looks alone.
    static func seen(_ place: Destination, _ times: Int) throws -> [Record] {
        try (0 ..< times).map { try Sessions.sampled(place, from: Double($0)) }
    }

    /// The addresses are what such a day is of. A port of this Mac is there, as many connections as it had, and no
    /// address stands behind it.
    @Test func `on a day with no names the addresses come first, then what is not kept, and this Mac last`() throws {
        let mac = try Self.seen(Places.thisMac(5432), 9)
        let records = try mac + Self.seen(LedgerWords.address(1, .notCovered), 1) + Self.seen(.notKept, 5)
            + Self.seen(LedgerWords.address(2, .notCovered), 3)
        let addresses = ["203.0.113.2", "203.0.113.1"]
        #expect(try Self.titles(Self.fold(records, knowing: .looks).all) == addresses + ["Not kept", "This Mac"])
        #expect(try Self.titles(Self.fold(records).all) == ["This Mac", "Not kept"] + addresses)
    }

    /// The sentence counts the addresses and leaves this Mac out, so the rows in sight and the line under them have to
    /// come to the same number: this Mac is never among those out of sight, and takes one row however many its ports.
    @Test func `on a day of addresses alone those out of sight are addresses, whatever this Mac's ports had`() throws {
        let addresses = try (10 ..< 20).flatMap { try Self.seen(LedgerWords.address($0, .notCovered), 2) }
        for times in [1, 5] {
            let ports = try (1 ... 12).flatMap { try Self.seen(Places.thisMac(8000 + $0), times) }
            let fold = try Self.fold(ports + addresses, knowing: .looks)
            #expect(Self.titles(fold.shown) == (10 ..< 17).map { "203.0.113.\($0)" } + ["This Mac"], "\(times)")
            #expect(fold.line?.text == "3 more.", "\(times)")
        }
        // Where names can be known a port is a place like any other.
        let fold = try Self.fold(Self.seen(Places.thisMac(8000), 1) + addresses)
        #expect(!Self.titles(fold.shown).contains("This Mac") && fold.line?.text == "3 more.")
    }

    /// A port is not said at 1×, so on such a day two of them would be two rows with the same words. One that the
    /// knowledge base has a name for says something else.
    @Test func `on a day of addresses alone this Mac's ports are one row, and one more for each name`() throws {
        let postgres = try Destination(
            naming: .thisMac(name: ServiceName(validated: ObservedString("Postgres")), port: .known(5432)),
            claim: nil,
            category: nil,
            ownerKnown: false
        )
        let ports = try (1 ... 12).flatMap { try Self.seen(Places.thisMac(8000 + $0), 3) } + Self.seen(postgres, 1)
        let address = try Self.seen(LedgerWords.address(1, .notCovered), 1)
        let fold = try Self.fold(ports + address, knowing: .looks)
        let words = fold.all.map { SessionPlaceRow($0, context: Sessions.context).detail?.sentence.text }
        #expect(Self.titles(fold.all) == ["203.0.113.1", "This Mac", "This Mac"])
        #expect(words == [nil, "this Mac only", "Postgres"] && fold.folded.isEmpty && fold.line == nil)
        // With an amount or a status beside it, each port is a row that says its own.
        for knowledge in [
            DayKnowledge(names: false, amounts: true, decisions: false),
            DayKnowledge(names: false, amounts: false, decisions: true),
            DayKnowledge(names: true, amounts: false, decisions: false),
        ] {
            #expect(try Self.fold(ports + address, knowing: knowledge).all.count == 14, "\(knowledge)")
        }
    }

    /// Inside a session a connection given as a browser's is read as any other whose place is not kept
    /// (`ConnectionActivity`), so the page has one row for them all.
    @Test func `what is not kept is one row of a session, a listed browser's connection among it`() throws {
        let fold = try Self.fold([Sessions.record(.ofBrowser), Sessions.record(.notKept), Sessions.service("GitHub")])
        #expect(fold.all.map { SessionGroup($0) } == [.ledger(.codeHosting), .ledger(.notKept)])
        #expect(fold.all.last?.connections == .exact(2))
    }

    // MARK: The fold

    @Test func `up to eight places are all in sight, with no line`() throws {
        let fold = try Self.fold((1 ... 8).map { try Sessions.service("S\($0)") })
        #expect(fold.all.count == 8 && fold.folded.isEmpty && fold.line == nil)
        #expect(try Self.fold([]).all.isEmpty)
    }

    /// Largest across the whole ledger, not in each group, and in the ledger's own order.
    @Test func `past eight the largest are in sight, in their own places`() throws {
        let small = try (1 ... 6).map { try Sessions.service("Small-\($0)", received: UInt64($0) + 200) }
        let large = try (1 ... 8).map {
            try Sessions.record(
                LedgerWords.service("large-\($0)", "Large-\($0)", owner: nil, category: .contentDelivery),
                received: 1000 * UInt64($0)
            )
        }
        let fold = try Self.fold(small + large)
        #expect(Self.titles(fold.shown) == (1 ... 8).reversed().map { "Large-\($0)" })
        #expect(fold.folded.count == 6 && fold.shown.count + fold.folded.count == fold.all.count)
        #expect(fold.line?.text == "6 more, all in scope.")
    }

    /// However little it carried: a note, a hold and a stop are in sight, and so is what was not kept, which nothing
    /// else on the page says.
    @Test func `what stands out and what is not kept are never out of sight`() throws {
        let calm = try (1 ... 9).map { try Sessions.service("Large-\($0)", received: 1_000_000) }
        let worth = try [
            Self.decided(Sessions.service("Noted", received: 1), .note, .inScopeNew),
            Self.decided(Sessions.service("Held", received: 1), .hold, .scored),
            Self.decided(Sessions.service("Stopped", received: 1), .stop, .never),
            Sessions.record(.notKept, received: 1),
        ]
        let fold = try Self.fold(calm + worth)
        #expect(fold.shown.count == 8)
        #expect(Set(Self.titles(fold.shown)).isSuperset(of: ["Noted", "Held", "Stopped", "Not kept"]))
        let stops = try (1 ... 10).map {
            try Self.decided(Sessions.record(Places.host("h\($0).example"), sent: 0), .stop, .never)
        }
        let many = try Self.fold(calm + worth + stops)
        #expect(many.shown.count == 14 && many.folded.count == 9)
        #expect(!Self.titles(many.shown).contains { $0.hasPrefix("Large") })
    }

    // MARK: The line

    /// No status is claimed for a place that has none: before the filter runs nothing decides, and every place reads
    /// "Seen only".
    @Test func `the line says "in scope" only when every place it stands for is`() throws {
        let shown = try (1 ... 8).map { try Sessions.service("Large-\($0)", received: 1_000_000) }
        let calm = try (1 ... 3).map { try Sessions.service("Small-\($0)", received: 1) }
        #expect(try Self.fold(shown + calm).line?.text == "3 more, all in scope.")
        #expect(try Self.fold(shown + calm.prefix(1)).line?.text == "1 more, in scope.")
        let allowed = Self.decided(calm[0], .pass, .rule)
        #expect(try Self.fold(shown + [allowed] + calm.dropFirst()).line?.text == "3 more.")
        #expect(try Self.fold(shown + [allowed]).line?.text == "1 more.")
        let seen = (shown + calm).map { Self.decided($0, nil, nil) }
        #expect(try Self.fold(seen).line?.text == "3 more.")
    }

    @Test func `nothing of a fold is printed`() throws {
        let fold = try Self.fold([Sessions.record(Places.host("api.b.example"))])
        #expect(String(describing: fold) == SessionFold.placeholder)
        #expect(Mirror(reflecting: fold).children.isEmpty)
    }
}
