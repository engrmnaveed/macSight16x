// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightExplain
import Testing

/// "How long Sight keeps things" (M6-16): four rows, each true of every kind of record in it.
struct KeepingRowTests {
    static let rows = KeepingRow.rows(formatter: Formats.formatter)

    @Test func `the rows, word for word`() {
        #expect(Self.rows.map(\.title) == ["30 days", "31 days", "1 year", "Not stored"])
        #expect(Self.rows.map(\.text) == [
            "Each connection Sight saw: which program, what it was connected to, and when. The folder each agent's "
                + "session ran in. When Sight first and last saw that a program was connected to a place, counted from "
                + "the last time.",
            "How many of each program's connections Sight saw, minute by minute, and what the program was connected "
                + "to.",
            "How many of each program's connections Sight saw, hour by hour, and never an address. Agents' sessions. "
                + "This Mac's vitals, by the hour after 31 days. When Sight was looking.",
            "What the apps on your list of browsers are connected to, unless an agent opened them. Sight holds it in "
                + "memory for up to 10 min after a connection ends. If Sight doesn't recognize a browser in time, "
                + "an address can still be stored.",
        ])
        #expect(Self.rows.map(\.id) == KeepingRow.Span.allCases)
    }

    /// This version looks at intervals, so a connection that was over before the next look is in no row. Each row that
    /// has connections says that they are those Sight saw. None speaks of a service's name, which it does not know.
    @Test func `the connections of a row are those that were seen`() {
        let rows = Self.rows.filter { $0.id != .neverStored }
        #expect(rows.count == 3)
        for row in rows {
            let first = row.text.prefix { $0 != ":" && $0 != "," && $0 != "." }
            #expect(first.contains("connection") && first.hasSuffix("Sight saw"), "\(first)")
            #expect(!row.text.contains("service"), "\(row.text)")
        }
    }

    /// What a browser is connected to in an agent's session is kept with the agent, so no place on the page may say
    /// without that exception that it is not kept. Nor may one say it of browsers in general: one that is not on the
    /// list is kept like any other app.
    @Test func `nothing is said to be never stored that is stored for an agent`() throws {
        let row = try #require(Self.rows.first { $0.id == .neverStored }).text
        let captions = [nil, [BrowserListWordsTests.browser(1)], [1, 2].map { BrowserListWordsTests.browser($0) }]
            .map { BrowserListText.rowCaption($0, formatter: Formats.formatter) }
        #expect(Set(captions).count == 3)
        let said = "the apps on your list of browsers are connected to, unless an agent opened them."
        for text in captions + [row] {
            #expect(text.contains(said), "\(text)")
        }
        // Where the person decides, of one app: what is no longer kept, and what is cleared.
        let app = ObservedString("Orbit")
        let question = BrowserQuestion.adding(app, context: BrowserListWordsTests.context)
        #expect(try #require(question.lines.first).contains("before, unless an agent opened it."))
    }

    /// Each row has one time: were one kind in it to get another, its row would say what is not so.
    @Test(arguments: KeepingRow.Span.allCases)
    func `every kind in a row is kept for the time the row says`(id: KeepingRow.Span) throws {
        let kinds = KeptRecord.allCases.filter { $0.told == .row(id) }
        let title = try #require(Self.rows.first { $0.id == id }).title
        guard id != .neverStored else {
            #expect(kinds.isEmpty)
            return
        }
        #expect(!kinds.isEmpty)
        for kind in kinds {
            #expect(Formats.formatter.retention(kind.time) == title, "\(kind)")
        }
    }

    @Test func `a time said in a row's sentence is the kind's own`() throws {
        for kind in KeptRecord.allCases {
            guard case let .sentence(id) = kind.told else { continue }
            let text = try #require(Self.rows.first { $0.id == id }).text
            #expect(text.contains(" \(Formats.formatter.retention(kind.time))"), "\(kind)")
        }
    }

    /// What the page leaves out, so that nothing drops out of it unseen.
    @Test func `only two kinds are left to the help page`() {
        #expect(KeptRecord.allCases.filter { $0.told == .helpPage } == [.sessionPrograms, .vitalsMinutes])
    }
}
