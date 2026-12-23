// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The day's connections rolled up by destination, as a ledger gives them at a moment (`DestinationLedger.day`).
///
/// It is a value of facts, never words: the sentences, the order of the rows, which of them fold and what may be said
/// of the day as a whole are the words' to decide.
public struct LedgerDay: Sendable, Equatable {
    /// When the day began, as the caller gave it.
    public let start: Date

    /// Whose connections it counts.
    public let scope: LedgerScope

    /// One entry for each place, in the order the places were first seen.
    public let entries: [LedgerEntry]

    /// How much of the day Sight could see.
    public let coverage: LedgerCoverage

    /// Makes a day.
    public init(start: Date, scope: LedgerScope, entries: [LedgerEntry], coverage: LedgerCoverage) {
        self.start = start
        self.scope = scope
        self.entries = entries
        self.coverage = coverage
    }
}

extension LedgerDay: PlaceholderPrinting {
    /// A fixed placeholder. The names, the hosts and the addresses are never printed.
    public static let placeholder = "<ledger day>"
}
