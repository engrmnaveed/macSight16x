// SPDX-License-Identifier: Apache-2.0

import SightCore

/// The one amount beside a place of a session's ledger (B7), in words that say which way the data went: "received 6.2
/// MB", "sent at least 8.0 KB", "nothing was sent".
///
/// - **A place whose status is a hold or a stop** says what left this Mac, never what would have been sent.
/// - **A place Sight does not recognize** says what was sent to it, as the destinations card does, so that the two
///   cards say one place alike.
/// - **Every other place** says the larger of the two directions, received where they are the same.
///
/// It says "at least" where the ledger does. "Nothing" is said only when every connection's count is known to be zero
/// and none can have been missed; where some may have been and nothing was counted the amount is not known, never "at
/// least 0 bytes" (hard rule 12).
///
/// Where no source of the day counts data the page has no amounts at all (`DayKnowledge.amounts`), or "not known" would
/// stand in every row and say nothing of any.
public struct SessionAmount: Sendable, Hashable {
    /// What the words say of the amount.
    public enum Kind: Sendable, Hashable, CaseIterable {
        case exact
        case atLeast
        case notKnown
        /// Known to be nothing.
        case nothing
    }

    /// What the words say of the amount.
    public let kind: Kind

    /// The words.
    public let text: String

    /// The amount of a place whose status is `status`.
    init(_ entry: LedgerEntry, status: VerdictWord, formatter: SightFormatter) {
        let (sent, received) = (entry.bytes.sent, entry.bytes.received)
        if entry.showsSentAlone || status.isHeldOrStopped {
            let nothing: SessionKey = entry.openConnections > 0 ? .nothingSentYet : .nothingSent
            self.init(sent, .sent, nothing: sent == .exact(0) ? nothing : nil, formatter)
        } else {
            let isSent = (sent.number ?? 0) > (received.number ?? 0)
            let isNothing = sent == .exact(0) && received == .exact(0)
            self.init(
                isSent ? sent : received,
                isSent ? .sent : .received,
                nothing: isNothing ? .nothingMoved : nil,
                formatter
            )
        }
    }

    private init(_ amount: LedgerAmount, _ way: SummaryKey, nothing: SessionKey?, _ formatter: SightFormatter) {
        if let nothing {
            kind = .nothing
            text = nothing.text()
            return
        }
        // An amount past what the formatter can show reads as not known, as on the destinations card.
        guard let number = amount.number, number > 0, let size = ConnectionForm.size(number, formatter) else {
            kind = .notKnown
            text = SessionKey.amountNotKnown.text()
            return
        }
        if case .exact = amount {
            kind = .exact
            text = way.text(size)
        } else {
            kind = .atLeast
            text = way.text(ConnectionPhrase.atLeast.text(size))
        }
    }
}

private extension VerdictWord {
    /// Whether the policy held a connection to the place or stopped one.
    var isHeldOrStopped: Bool {
        switch self {
        case .held, .heldAnswerNotKnown, .stopped, .stoppedByYou: true
        case .inScope, .allowed, .new, .noted, .notAConnection, .notDecided: false
        }
    }
}
