// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Which programs of a day a list by program shows before "Show all", and what it says of the rest (the lead's ruling
/// R1 on M2-13): the first `LedgerFold.rows`, and every agent, bot, possible agent and app with an agent inside
/// whatever the number, since they come first in the order (`LedgerByProgram`). After it the list shows
/// `LedgerFold.rowsOpened` at most.
///
/// "This Mac only" is a row of its own under them (`ThisMacRow`): it always shows, and is no program, so no count here
/// has it.
public struct ProgramFold: Sendable, Equatable {
    /// The programs that show, in the order of the list.
    public let shown: [LedgerProgram]

    /// "16 more apps.", or `nil` when every program shows.
    public let footer: Sentence?

    /// "Show all 28", or "Show the first 200" where there are more, and `nil` when every program shows or the list has
    /// been opened.
    public let showAll: Sentence?

    /// Folds the programs of a day. `isOpen` says that "Show all" was chosen.
    public init(_ day: LedgerByProgram, isOpen: Bool = false, context: SentenceContext) {
        let all = day.programs
        let most = LedgerFold.rowsOpened
        let first = isOpen ? most : max(LedgerFold.rows, all.count(where: \.isNeverFolded))
        shown = Array(all.prefix(min(first, most)))
        let hidden = all.count - shown.count
        guard hidden > 0 else {
            footer = nil
            showAll = nil
            return
        }
        let formatter = context.formatter
        let more = Plural.key(for: hidden, one: LedgerFoldKey.moreApp, other: .moreApps).text(formatter.count(hidden))
        footer = Sentence(body: AgentStatusKey.oneClause.text(more))
        guard shown.count < most else {
            showAll = nil
            return
        }
        let key: LedgerFoldKey = all.count > most ? .showFirst : .showAll
        showAll = Sentence(body: key.text(formatter.count(min(all.count, most))))
    }
}

public extension LedgerByProgram {
    /// "Some apps that were online may not be listed here.", or `nil` when every program is.
    func programsNotListed() -> Sentence? {
        mayMissPrograms ? Sentence(body: LedgerRestKey.someAppsNotListed.text()) : nil
    }
}

extension ProgramFold: PlaceholderPrinting {
    /// A fixed placeholder. The names, the hosts and the addresses are never printed.
    public static let placeholder = "<program fold>"
}
