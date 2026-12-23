// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet

/// A 4× row's Sent or Received cell (B4): an amount through the formatter, said to be a lower bound or not known where
/// the counts say so, and never shown as zero when it is not known (hard rule 12).
///
/// - **Exact** when every connection in the row ended with known counts, the grouper followed each (`Burst.bytes`) and
///   no gap may have left the counts short: "2.1 MB", "0 bytes".
/// - **At least** where one may have (`Burst.countsAreLeast`): in a row of any class with a connection a gap started in
///   the life of, and in a held line with a gap inside: "At least 1.2 MB". "At least 0 bytes" says nothing and reads as
///   zero, so such a row's zero is **not known** and has no number, as in the day's ledger (`LedgerAmount`).
/// - **Not known yet** while a connection in the row is open and its count is still to be reported, and **not known**
///   otherwise: a provider that cannot count (`UnknownReason.notCovered`), open or not, a count a record lacked, a
///   connection the grouper could not follow, a sum past what the formatter shows, or a held line left with no
///   connection.
/// - **"0 of 1.2 MB"** in Sent, for an exact zero of an upload that Sight held: how much was kept back. Said only where
///   the hold waits or ended in a stop, and the amount tried is known and not zero. Its number is still 0, what was
///   sent. While a held connection is open its count is still to come, so its cell is "Not known yet".
///
/// The cell carries its number beside its text (`bytes`), so that a table sorts or compares amounts without reading
/// the text.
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

    /// How much was sent or received, in bytes: the whole for `exact`, the least it may be for `atLeast`, and `nil`
    /// when it is not known.
    public let bytes: UInt64?

    /// A burst's Sent cell: what was sent, or "0 of 1.2 MB" for a held upload of which nothing left.
    public static func sent(_ burst: Burst, formatter: SightFormatter) -> AmountCell {
        let count = sentCount(burst, formatter: formatter)
        guard let size = keptBack(burst, formatter: formatter) else { return count }
        return AmountCell(
            kind: count.kind,
            text: AgentStatusKey.shownOf.text(formatter.count(0), size),
            bytes: count.bytes
        )
    }

    /// What a burst sent and no more, for words that add the held amount themselves, as the inspector's do.
    static func sentCount(_ burst: Burst, formatter: SightFormatter) -> AmountCell {
        AmountCell(burst, formatter: formatter, \.sent)
    }

    /// A burst's Received cell.
    public static func received(_ burst: Burst, formatter: SightFormatter) -> AmountCell {
        AmountCell(burst, formatter: formatter, \.received)
    }

    /// How much a hold kept back, or `nil` unless it is known that nothing at all was sent, exactly how much was tried,
    /// and that it was something; and the hold was not let through, nor closed with no answer known.
    private static func keptBack(_ burst: Burst, formatter: SightFormatter) -> String? {
        guard case let .held(hold) = burst.line, hold.attempted != .known(0) else { return nil }
        let held = ConnectionForm.held(burst, hold, formatter: formatter)
        guard held.nothingSent, held.outcome == .waiting || held.outcome.isStopped, case let .exact(size) = held.amount
        else { return nil }
        return size
    }

    private init(kind: Kind, text: String, bytes: UInt64?) {
        self.kind = kind
        self.text = text
        self.bytes = bytes
    }

    private init(_ burst: Burst, formatter: SightFormatter, _ direction: KeyPath<ByteCounts, UInt64>) {
        guard case let .known(counts) = burst.bytes,
              let size = ConnectionForm.size(counts[keyPath: direction], formatter)
        else {
            let toBeReported = burst.bytes == .unknown(.notReported) && burst.openConnections > 0
            kind = toBeReported ? .notKnownYet : .notKnown
            text = (toBeReported ? RowKey.notKnownYet : RowKey.notKnown).text()
            bytes = nil
            return
        }
        let count = counts[keyPath: direction]
        guard burst.countsAreLeast else {
            kind = .exact
            text = size
            bytes = count
            return
        }
        kind = count > 0 ? .atLeast : .notKnown
        text = count > 0 ? RowKey.atLeast.text(size) : RowKey.notKnown.text()
        bytes = count > 0 ? count : nil
    }
}
