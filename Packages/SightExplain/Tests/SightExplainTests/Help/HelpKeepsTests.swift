// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightExplain
import Testing

private extension KeptRecord {
    /// What the page says of the kind. A new kind does not build before it has words here.
    var helpWords: String {
        switch self {
        case .connections: "Each connection Sight saw: which program, what it was connected to, and when."
        case .sessionDetails: "The folder each agent's session ran in."
        case .contacts: "When Sight first and last saw that a program was connected to a place"
        case .connectionMinutes: "How many of each program's connections Sight saw, minute by minute"
        case .connectionHours: "How many of each program's connections Sight saw, hour by hour"
        case .sessions: "Agents' sessions."
        case .sessionPrograms: "Where the program of each agent's session is on this Mac."
        case .coverage: "When Sight was looking."
        case .vitalsMinutes: "This Mac's vitals, minute by minute."
        case .vitalsQuarterHours: "This Mac's vitals, every quarter of an hour."
        case .vitalsHours: "This Mac's vitals, by the hour after"
        case .browsersPlaces: "What the apps on your list of browsers are connected to, unless an agent opened them."
        }
    }
}

/// "What Sight keeps" and "Removing Sight" (M6-04): every kind of record has its time there, and every place to delete
/// by hand is one the uninstall knows.
struct HelpKeepsTests {
    @Test(arguments: KeptRecord.allCases)
    func `every kind has its words in the row of its own time`(kind: KeptRecord) throws {
        let row = HelpKeeps.row(kind.helpRow, looks: true, Formats.formatter)
        guard case let .row(name, text) = try #require(row) else {
            Issue.record("not a row")
            return
        }
        #expect(text.contains(kind.helpWords), "\(text)")
        let time = Formats.formatter.retention(kind.time)
        if kind == .browsersPlaces {
            #expect(name == "Never stored" && text.contains("in memory for up to \(time) after"))
        } else {
            #expect(name == time)
        }
        // The row is on the page.
        let onPage = HelpPages.whole.page(.keeps)?.sections
            .first { $0.heading == PrivacyAndDataText.keeping }?.blocks ?? []
        #expect(onPage.contains(.row(name: name, text: text)))
    }

    /// Settings says of itself that there is more to say (`KeptRecord.told`). It is here.
    @Test func `what Settings leaves to the help page is on it`() {
        let left = KeptRecord.allCases.filter { $0.told == .helpPage }
        #expect(!left.isEmpty)
        let settings = KeepingRowTests.rows.map(\.text).joined(separator: " ")
        #expect(left.allSatisfy { !settings.contains($0.helpWords) })
    }

    /// Where Settings has a row for a time, the page has that row's words whole, and may add to them.
    @Test(arguments: KeepingRowTests.rows)
    func `the rows of Settings are on the page`(row: KeepingRow) {
        let blocks = HelpPages.whole.page(.keeps)?.sections.flatMap(\.blocks) ?? []
        #expect(blocks.contains { block in
            guard case let .row(name, text) = block else { return false }
            return name == row.title && text.hasPrefix(row.text)
        })
    }

    /// Without connections, the vitals are all that is kept, and no row speaks of a program or an agent.
    @Test func `a copy that sees no connections says how long its vitals are kept`() {
        let rows = HelpKeeps.Row.allCases.compactMap { HelpKeeps.row($0, looks: false, Formats.formatter) }
        #expect(rows == [
            .row(name: "2 days", text: "This Mac's vitals, minute by minute."),
            .row(name: "31 days", text: "This Mac's vitals, every quarter of an hour."),
            .row(name: "1 year", text: "This Mac's vitals, hour by hour."),
        ])
    }

    @Test func `the times of clearing out are spoken from their figures`() throws {
        let text = try #require(HelpPages.whole.text(.keeps, "When things stay longer"))
        #expect(text.contains("It never does so in the first 15 min after it starts."))
        #expect(text.contains("a connection goes the first day it runs after the 30 days are over."))
        #expect(text.contains("for more than 8 days at a time, connections can stay for up to 56 days and the longest"))
        #expect(text.contains("are gone after about 2 weeks of daily use."))
    }

    // MARK: - Removing

    /// The page names the folder of the record and the uninstall's own leftovers, and no other place.
    @Test func `the places to delete by hand are those the uninstall goes by`() {
        for parts in [[], Set(HelpPart.allCases)] {
            let places = HelpPages(parts).page(.removing)?.sections.flatMap(\.blocks).compactMap(\.path)
            #expect(places == ["~/\(UninstallNotice.recordFolder)"]
                + UninstallLeftover.allCases.map { "~/Library/\($0.pathInLibrary)" })
        }
    }

    /// The question where every account opens the app says the most, so the page takes that one, whole.
    @Test func `the page says all that the uninstall's question says`() throws {
        let question = UninstallQuestion(app: .movesForEveryAccount, isDemo: false)
        let blocks = try #require(HelpPages.whole.page(.removing)).sections.flatMap(\.blocks)
        for line in question.lines {
            #expect(blocks.contains(.text(line)))
        }
        let choices = question.choices.filter { $0.answer != .cancel }
        #expect(choices.count == 2)
        for choice in choices {
            #expect(blocks.contains(.row(name: choice.label, text: choice.consequence)))
        }
    }
}
