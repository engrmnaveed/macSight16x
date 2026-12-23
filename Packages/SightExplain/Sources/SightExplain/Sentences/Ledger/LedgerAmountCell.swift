// SPDX-License-Identifier: Apache-2.0

import SightCore

/// The Data today cell of a place's row (B9), as words and as what they say of the amount.
///
/// - **A recognized service, this Mac and the rows of what is not kept** show both directions together ("13 MB").
/// - **A place Sight does not recognize** shows what was sent to it, since what left this Mac is the question there. It
///   says so ("120 KB sent"): the column's title alone would make it read as all the data there was.
///
/// It says "at least" where the ledger does, and "Not known" where no count says anything, never zero (hard rule 12).
/// "Nothing sent" is said only when every connection's count is known to be zero and none can have been missed, and
/// "Nothing sent yet" while one of them is open.
public struct LedgerAmountCell: Sendable, Hashable {
    /// What the words say of the amount.
    public enum Kind: Sendable, Hashable, CaseIterable {
        case exact
        case atLeast
        case notKnown
        /// Known to be nothing, of a place whose sent amount is shown.
        case nothingSent
    }

    /// What the words say of the amount.
    public let kind: Kind

    /// The cell's words.
    public let text: String

    /// The cell of a place.
    public init(_ entry: LedgerEntry, formatter: SightFormatter) {
        let isSent = entry.showsSentAlone
        let amount = entry.shownAmount
        // An amount past what the formatter can show reads as not known, as in the timeline's rows.
        guard let size = amount.number.flatMap({ ConnectionForm.size($0, formatter) }) else {
            kind = .notKnown
            text = RowKey.notKnown.text()
            return
        }
        switch amount {
        case .exact(0) where isSent:
            kind = .nothingSent
            text = (entry.openConnections > 0 ? LedgerKey.nothingSentYet : .nothingSent).text()
        case .exact:
            kind = .exact
            text = isSent ? LedgerKey.sent.text(size) : size
        case .atLeast, .notKnown:
            kind = .atLeast
            text = isSent ? LedgerKey.sentAtLeast.text(size) : RowKey.atLeast.text(size)
        }
    }
}

extension LedgerEntry {
    /// Whether the row shows what was sent alone, as it does of a place Sight does not recognize.
    var showsSentAlone: Bool {
        LedgerGroup(self) == .unrecognized
    }

    /// The amount the Data today column shows of the place.
    var shownAmount: LedgerAmount {
        showsSentAlone ? bytes.sent : bytes.total
    }
}

extension LedgerAmount {
    /// The number the amount gives, whole or at least, or `nil` when it is not known.
    var number: UInt64? {
        switch self {
        case let .exact(bytes), let .atLeast(bytes): bytes
        case .notKnown: nil
        }
    }
}
