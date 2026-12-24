// SPDX-License-Identifier: Apache-2.0

@testable import SightUI
import Testing

/// What a session's ledger draws before and after "Show all" (views.md §14.8): the maker's order, a fold whose words
/// stay true, and a new, held, stopped or not kept row always in sight.
struct SessionLedgerTests {
    typealias Samples = SessionSamples

    private func ids(_ shown: AgentSessionLedger.Shown) -> [String] {
        shown.entries.map(\.row.id.rawValue)
    }

    private func ledger(_ rows: [AgentSessionRow], folding: [String]? = nil) -> AgentSessionLedger {
        Samples.ledger(caption: "", rows, fold: folding.map {
            AgentSessionLedger.Fold(rows: Set($0.map(NetworkRow.Identity.init)), words: "the fold's words")
        })
    }

    private func rows(_ count: Int, status: NetworkStatus = .inScope) -> [AgentSessionRow] {
        (0 ..< count).map { Samples.row("row.\($0)", NetworkSamples.codeHosting, "Sample", "", status: status) }
    }

    @Test func `the frame's ledger shows eight rows and folds six, with the fold's words`() {
        let shown = Samples.ledger.shown(all: false)
        #expect(ids(shown) == ["anthropic", "github", "npm", "pypi", "acme", "telemetry", "this-mac", "files-drop"])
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
        #expect(folded == ["anthropic", "github", "npm", "acme", "telemetry", "this-mac", "files-drop"])
        let all = Samples.ledger.shown(all: true).entries.filter(\.startsGroup).map(\.row.id.rawValue)
        #expect(all == ["anthropic", "github", "npm", "mdn", "acme", "telemetry", "jsdelivr", "this-mac", "files-drop"])
    }

    /// Nothing would say what the hairline between two of its rows is for.
    @Test func `a ledger with no column for the category is one group`() {
        for all in [false, true] {
            let shown = Samples.sampled.ledger?.shown(all: all)
            #expect(shown?.entries.map(\.startsGroup) == [true] + Array(repeating: false, count: all ? 16 : 7))
            #expect(shown?.words == (all ? nil : "9 more."))
        }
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

    /// "Unrecognized" is the last category, so in a long session a stopped row stands past the bound. The bound falls
    /// on the calm rows, with a fold and without, and the line under them counts the rest.
    @Test(arguments: NetworkStatus.allCases, [nil, ["row.0", "odd"]])
    func `a new, held or stopped row past the bound is drawn, in its place`(
        status: NetworkStatus,
        folding: [String]?
    ) {
        let row = Samples.row("odd", NetworkSamples.unrecognized, "Sample", "", status: status)
        let shown = ledger(rows(60) + [row], folding: folding).shown(all: false)
        #expect(ids(shown).contains("odd") == status.isNotable)
        #expect(!status.isNotable || ids(shown).last == "odd")
        #expect(shown.entries.count == AgentsPage.rowsShown && shown.hidden == 61 - AgentsPage.rowsShown)
        #expect(shown.words == nil)
        let calm = AgentsPage.rowsShown - (status.isNotable ? 1 : 0)
        let first = folding == nil ? 0 : 1
        #expect(Array(ids(shown).prefix(calm)) == (first ..< first + calm).map { "row.\($0)" })
    }

    /// It is the one row that says something is missing, so it is treated as one that stands out, though its status is
    /// calm.
    @Test(arguments: [nil, ["row.0", "odd"]])
    func `a row whose place is not kept is never out of sight`(folding: [String]?) {
        let row = Samples.row(
            "odd", NetworkGroup(kind: .notKept, title: "Not kept"), "Not kept", "not known", status: .seenOnly,
            word: "Seen only"
        )
        for all in [rows(3) + [row], rows(60) + [row]] {
            let shown = ledger(all, folding: folding).shown(all: false)
            #expect(ids(shown).last == "odd")
            #expect(shown.entries.count <= AgentsPage.rowsShown)
        }
    }

    @Test func `more notable rows than the bound are all drawn, and then no calm one is`() {
        let stopped = (0 ..< 70).map { place in
            Samples.row("stop.\(place)", NetworkSamples.unrecognized, "Sample", "", status: .stopped)
        }
        let shown = ledger(rows(5) + stopped).shown(all: false)
        #expect(ids(shown) == stopped.map(\.id.rawValue))
        #expect(shown.hidden == 5)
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

    /// A browser inside a session is the agent's activity, so where it went is kept (`decisions.md` #98, point 1).
    @Test func `no sample of a session has a browser's row, which would say its place is not kept`() {
        let rows = [Samples.ledger, Samples.bot.ledger].compactMap(\.self).flatMap(\.rows)
        #expect(rows.count == 17 && !rows.contains { $0.group.kind == .browsers })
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
        for name in ["Claude Code", "acme-api", "files.drop.example", "this Mac only", "npx", "credentials"] {
            #expect(!printed.contains(name), "\(name)")
        }
    }
}
