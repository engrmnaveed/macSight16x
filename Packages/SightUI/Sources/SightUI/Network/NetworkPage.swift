// SPDX-License-Identifier: Apache-2.0

import Foundation

/// What the Network section shows, as the feed gives it. Until the pieces after the ledger's rows (the summary sentence
/// and the other states of F4), it is the ledger, or why there is none; they add their cases and what goes with them.
public enum NetworkPage: Sendable, Hashable {
    /// The day's destinations cannot be shown now, with the reason in words that name no observed text.
    case unavailable(NetworkUnavailable)
    /// The day's destinations, by service.
    case ledger(NetworkLedger)
}

/// Why the destinations cannot be shown, in words the page's maker chose: "Connections aren't visible yet." while this
/// build has no source of them (F4), or that reading them took too long. They name no observed text, so they are plain
/// strings.
public struct NetworkUnavailable: Sendable, Hashable {
    /// What is the matter, in `heading` ("Connections aren't visible yet.").
    public let title: String

    /// Why, or what happens next, in `body` under the title, or `nil`.
    public let detail: String?

    /// Makes the words of an unavailable page.
    public init(title: String, detail: String? = nil) {
        self.title = title
        self.detail = detail
    }
}
