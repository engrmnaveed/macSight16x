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
        func seen(_ address: UInt8, _ times: Int) throws -> [Record] {
            try (0 ..< times).map { try Sessions.sampled(LedgerWords.address(address, .notCovered), from: Double($0)) }
        }
        let few = try (1 ... 9).flatMap { try seen(UInt8($0), 1) }
        let many = try seen(20, 3) + seen(21, 5)
        let fold = try Self.fold(few + many)
        #expect(Self.titles(fold.all).prefix(3) == ["203.0.113.21", "203.0.113.20", "203.0.113.1"])
        #expect(fold.shown.count == 8 && fold.line?.text == "3 more.")
        #expect(Self.titles(fold.shown).prefix(2) == ["203.0.113.21", "203.0.113.20"])
    }

    /// The addresses are what such a day is of. A port of this Mac is there, as many connections as it had, and no
    /// address stands behind it.
    @Test func `on a day with no names the addresses come first, then what is not kept, and this Mac last`() throws {
        func seen(_ place: Destination, _ times: Int) throws -> [Record] {
            try (0 ..< times).map { try Sessions.sampled(place, from: Double($0)) }
        }
        let mac = try seen(Places.thisMac(5432), 9)
        let records = try mac + seen(LedgerWords.address(1, .notCovered), 1) + seen(.notKept, 5)
            + seen(LedgerWords.address(2, .notCovered), 3)
        let addresses = ["203.0.113.2", "203.0.113.1"]
        #expect(try Self.titles(Self.fold(records, knowing: .looks).all) == addresses + ["Not kept", "This Mac"])
        #expect(try Self.titles(Self.fold(records).all) == ["This Mac", "Not kept"] + addresses)
        // In sight by how many connections it had, and still last there.
        let many = try (10 ..< 20).map { try Sessions.sampled(LedgerWords.address($0, .notCovered), from: 0) }
        let fold = try Self.fold(mac + many, knowing: .looks)
        #expect(fold.shown.count == 8 && Self.titles(fold.shown).last == "This Mac")
        #expect(fold.line?.text == "3 more.")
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
