// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The day's connections rolled up by destination, as a ledger gives them at a moment (`DestinationLedger.day(at:)`).
///
/// It is a value of facts, never words: the sentences, the order of the rows, which of them fold and what may be said
/// of the day as a whole are the words' to decide.
public struct LedgerDay: Sendable, Equatable {
    /// When the day began, as the caller gave it.
    public let start: Date

    /// Whose connections it counts.
    public let scope: LedgerScope

    /// One entry for each place listed, in the order the places were first seen.
    public let entries: [LedgerEntry]

    /// The places past the most a day lists, added up: at most one element an account, the person's first, and none
    /// when every place is listed. Whoever shows the entries as the whole day says these too.
    public let rest: [LedgerRest]

    /// How much of the time the ledger covers Sight could see.
    public let coverage: LedgerCoverage

    /// Makes a day.
    public init(
        start: Date,
        scope: LedgerScope,
        entries: [LedgerEntry],
        rest: [LedgerRest],
        coverage: LedgerCoverage
    ) {
        self.start = start
        self.scope = scope
        self.entries = entries
        self.rest = rest
        self.coverage = coverage
    }

    /// All that one account's connections carried in the time the ledger covers: the places listed and the rest, which
    /// the entries alone would leave out. Each direction is exact only when every place's amount is, and not known when
    /// none is known. The accounts are never added together (`../decisions.md` #62 a).
    public func bytes(of account: Subject.Account) -> LedgerBytes {
        let all = entries.filter { $0.account == account }.map(\.bytes)
            + rest.filter { $0.account == account }.map(\.bytes)
        return LedgerBytes(sent: .sum(all.map(\.sent)), received: .sum(all.map(\.received)))
    }
}

extension LedgerDay: PlaceholderPrinting {
    /// A fixed placeholder. The names, the hosts and the addresses are never printed.
    public static let placeholder = "<ledger day>"
}
