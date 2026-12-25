// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightNet

/// The addresses a line at 1× stands for, which it opens to, each with when Sight saw the line's program connected to
/// it (`ConnectionLine.addresses`).
///
/// - **The one first seen last is at the top**, as the newest line of the timeline is.
/// - **A line lists `most` of them**, and says how many more there are: a list has a limit until it can be searched
///   (X5), and a program's row of Network's list has the same one.
/// - **The times are when Sight saw it**: between the first and the last a program can have been connected once or
///   again and again, and the words that show them say no more ("between 9:25 AM and 9:57 AM"). The last is when a
///   connection was last known to be open (`Burst.lastKnownOpen`), never when a look found it gone. So a time runs over
///   a gap that ends lines only where looks found one connection at both ends of it (views.md §12.4).
public struct ConnectionAddresses: Sendable, Hashable {
    /// The most addresses a line opens to.
    public static let most = ProgramRow.placesOpened

    /// One address of a line.
    public struct Address: Sendable, Hashable {
        /// The address as a sentence writes it ("203.0.113.42"), made from its bytes alone.
        public let text: String

        /// When a connection to it was first seen.
        public let first: Date

        /// When one was last known to be open, or `nil` while one is.
        public let last: Date?
    }

    /// The addresses, up to `most`.
    public let listed: [Address]

    /// "150 more addresses", or `nil` where every one is listed.
    public let more: Sentence?

    /// The addresses of a line's bursts, or `nil` for fewer than two: a line of one address names it, and what is on
    /// this Mac or not kept has none. `areOpen` says that the bursts' connections are open now.
    init?(of bursts: [Burst], areOpen: Bool, context: SentenceContext) {
        var seen: [InternetAddress: (first: Date, last: Date)] = [:]
        for burst in bursts {
            guard let address = burst.destination.unnamedAddress else { continue }
            // A burst's first moment can be the record that moved a connection there, which no look need have made.
            let first = burst.firstSighting.time
            let last = max(first, burst.lastKnownOpen)
            let known = seen[address]
            seen[address] = (min(known?.first ?? first, first), max(known?.last ?? last, last))
        }
        guard seen.count > 1 else { return nil }
        let addresses = seen.map { address, seen in
            Address(text: address.sentenceText, first: seen.first, last: areOpen ? nil : seen.last)
        }
        // Two first seen in one look are told apart by their text, so that the order is the same at each read.
        listed = Array(addresses.sorted { ($0.first, $0.text) > ($1.first, $1.text) }.prefix(Self.most))
        let left = seen.count - listed.count
        let key = Plural.key(for: left, one: LedgerFoldKey.moreAddress, other: .moreAddresses)
        more = left > 0 ? Sentence(body: key.text(context.formatter.count(left))) : nil
    }
}

extension ConnectionAddresses: PlaceholderPrinting {
    /// A fixed placeholder. The addresses are never printed.
    public static let placeholder = "<line's addresses>"
}

extension ConnectionAddresses.Address: PlaceholderPrinting {
    /// A fixed placeholder. The address is never printed.
    public static let placeholder = "<line's address>"
}
