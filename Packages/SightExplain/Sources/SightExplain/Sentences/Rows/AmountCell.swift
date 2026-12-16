// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet

/// A 4× row's Sent or Received cell (B4): an amount through the formatter, said to be a lower bound or not known where
/// the counts say so, and never shown as zero when it is not known (hard rule 12).
///
/// - **Exact** when every connection in the row ended with known counts and the grouper followed each (`Burst.bytes`):
///   "2.1 MB", "0 bytes".
/// - **At least** for a held line with a gap inside, whose connections joined to the hold during the gap may not have
///   been seen: "At least 1.2 MB". A flowing or stopped line is never joined across a gap, so its amount is complete
///   or not known.
/// - **Not known yet** while a connection in the row is open, and **not known** otherwise: a count a record lacked, a
///   connection the grouper could not follow, a provider that cannot count, a sum past what the formatter shows, or a
///   held line left with no connection.
public struct AmountCell: Sendable, Hashable {
    /// What the cell says of the amount.
    public enum Kind: Sendable, Hashable, CaseIterable {
        case exact
        case atLeast
        case notKnownYet
        case notKnown
    }

    /// What the cell says of the amount.
    public let kind: Kind

    /// The cell's text.
    public let text: String

    /// A burst's Sent cell.
    public static func sent(_ burst: Burst, formatter: SightFormatter) -> AmountCell {
        AmountCell(burst, formatter: formatter, \.sent)
    }

    /// A burst's Received cell.
    public static func received(_ burst: Burst, formatter: SightFormatter) -> AmountCell {
        AmountCell(burst, formatter: formatter, \.received)
    }

    private init(_ burst: Burst, formatter: SightFormatter, _ direction: KeyPath<ByteCounts, UInt64>) {
        guard case let .known(counts) = burst.bytes,
              let size = ConnectionForm.size(counts[keyPath: direction], formatter)
        else {
            kind = burst.openConnections > 0 ? .notKnownYet : .notKnown
            text = (kind == .notKnownYet ? RowKey.notKnownYet : RowKey.notKnown).text()
            return
        }
        if case let .held(hold) = burst.line, hold.gapInside {
            kind = .atLeast
            text = RowKey.atLeast.text(size)
        } else {
            kind = .exact
            text = size
        }
    }
}
