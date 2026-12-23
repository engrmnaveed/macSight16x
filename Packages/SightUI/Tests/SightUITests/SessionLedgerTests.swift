// SPDX-License-Identifier: Apache-2.0

@testable import SightUI
import Testing

/// What a session's ledger draws before and after "Show all" (views.md §14.6): the maker's order, a fold whose words
/// stay true, and a new, held or stopped row always in sight.
struct SessionLedgerTests {
    typealias Samples = SessionSamples

    private func ids(_ shown: AgentSessionLedger.Shown) -> [String] {
        shown.entries.map(\.row.id.rawValue)
    }

    private func ledger(_ rows: [AgentSessionRow], folding: [String]? = nil) -> AgentSessionLedger {
        AgentSessionLedger(caption: "", rows: rows, fold: folding.map {
            AgentSessionLedger.Fold(rows: Set($0.map(NetworkRow.Identity.init)), words: "the fold's words")
        })
    }

    private func rows(_ count: Int, status: NetworkStatus = .inScope) -> [AgentSessionRow] {
        (0 ..< count).map { Samples.row("row.\($0)", NetworkSamples.codeHosting, "Sample", "", status: status) }
    }

    @Test func `the frame's ledger shows eight rows and folds six, with the fold's words`() {
        let shown = Samples.ledger.shown(all: false)
        #expect(ids(shown) == ["anthropic", "github", "npm", "pypi", "acme", "telemetry", "postgres", "files-drop"])
        #expect(shown.hidden == 6 && shown.words == "6 more, all in scope.")
    }

    @Test func `show all draws every row in its own place, not after the others`() {
        let shown = Samples.ledger.shown(all: true)
        #expect(ids(shown) == Samples.rows.map(\.id.rawValue))
        #expect(shown.hidden == 0 && shown.words == nil)
        #expect(shown.entries.map(\.place) == Array(0 ..< 14))
    }

    @Test func `the first row of a category names it, folded or not`() {
        let folded = Samples.ledger.shown(all: false).entries.filter(\.startsGroup).map(\.row.id.rawValue)
        #expect(folded == ["anthropic", "github", "npm", "acme", "telemetry", "postgres", "files-drop"])
        let all = Samples.ledger.shown(all: true).entries.filter(\.startsGroup).map(\.row.id.rawValue)
        #expect(all == ["anthropic", "github", "npm", "mdn", "acme", "telemetry", "jsdelivr", "postgres", "files-drop"])
    }

    @Test(arguments: NetworkStatus.allCases)
    func `a new, held or stopped row is never folded, and the fold's words are then not used`(status: NetworkStatus) {
        let row = Samples.row("odd", NetworkSamples.unrecognized, "Sample", "", status: status)
        let shown = ledger(rows(3) + [row], folding: ["row.2", "odd"]).shown(all: false)
        #expect(ids(shown).contains("odd") == status.isNotable)
        #expect(shown.hidden == (status.isNotable ? 1 : 2))
        #expect((shown.words == nil) == status.isNotable)
    }

    @Test func `a long ledger is bounded, and says how many are not shown in the view's words`() {
        let shown = ledger(rows(80), folding: ["row.79"]).shown(all: false)
        #expect(shown.entries.count == AgentsPage.rowsShown)
        #expect(shown.hidden == 80 - AgentsPage.rowsShown)
        #expect(shown.words == nil, "\"1 more\" would not be true")
    }

    @Test func `a fold that names a row the ledger does not have has its words left out`() {
        let shown = ledger(rows(3), folding: ["row.1", "gone"]).shown(all: false)
        #expect(shown.hidden == 1 && shown.words == nil)
    }

    @Test func `with no fold every row is drawn and nothing is hidden`() {
        let shown = ledger(rows(3)).shown(all: false)
        #expect(shown.entries.count == 3 && shown.hidden == 0)
        #expect(ledger([]).shown(all: false).entries.isEmpty)
    }

    @Test func `a repeated identity is left out and counted`() {
        let ledger = ledger(rows(3) + rows(1))
        #expect(ledger.rows.count == 3 && ledger.omitted == 1)
    }

    @Test func `nothing observed is printed`() {
        let page = Samples.pageWatched
        var dumped = ""
        dump(page, to: &dumped)
        let printed = dumped + "\(page)" + String(reflecting: page)
        for name in ["Claude Code", "acme-api", "files.drop.example", "Postgres", "npx", "credentials"] {
            #expect(!printed.contains(name), "\(name)")
        }
    }
}
