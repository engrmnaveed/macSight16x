// SPDX-License-Identifier: Apache-2.0

import Foundation

/// One destination of a session (B7): its category, its name, what the policy did with it and how much data moved.
///
/// It is made of the parts the destinations ledger has (`NetworkRow`, B9), without the columns B7 does not draw. A
/// browser that runs inside the session is the agent's activity (decision #98), so its destinations are rows as the
/// rest are. A place that was not kept is a row too, and names no browser.
///
/// A row has every part whatever its day can know. Which of them are drawn and read is the ledger's to say
/// (`AgentSessionLedger.Columns`), for all its rows alike.
public struct AgentSessionRow: Sendable, Hashable, Identifiable {
    /// The row's identity, opaque and never printed.
    public let id: NetworkRow.Identity

    /// The category, named on the first row of its group.
    public let group: NetworkGroup

    /// The destination: a service's name, a host, an address, "This Mac", "Not kept".
    public let name: ActivityCellText

    /// Whether the name is words, a host or an address, which picks its type.
    public let content: NetworkRow.Content

    /// What goes with the name, after it on its line, or `nil`: "this Mac only" after "This Mac", as on the
    /// destinations card (`NetworkRow.detail` of a service's row).
    public let detail: ActivityCellText?

    /// What the policy did, which picks the glyph and the color.
    public let status: NetworkStatus

    /// The status's word: "In scope", "Stopped by you".
    public let statusText: String

    /// How much data moved, in words that say which way and how sure the figure is: "received 6.2 MB", "sent at least
    /// 8 KB", "nothing was sent", "not known".
    public let amount: String

    /// Makes a row.
    public init(
        id: NetworkRow.Identity,
        group: NetworkGroup,
        name: ActivityCellText,
        content: NetworkRow.Content = .words,
        detail: ActivityCellText? = nil,
        status: NetworkStatus,
        statusText: String,
        amount: String
    ) {
        self.id = id
        self.group = group
        self.name = name
        self.content = content
        self.detail = detail
        self.status = status
        self.statusText = statusText
        self.amount = amount
    }

    /// Whether the row is never put out of sight: what was new, held or stopped, and a place that was not kept, which
    /// is the one row that says something is missing.
    var staysInSight: Bool {
        status.isNotable || group.kind == .notKept
    }
}

extension AgentSessionRow: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// A placeholder. The words are never printed.
    public var description: String {
        "session row"
    }

    /// A placeholder. The words are never printed.
    public var debugDescription: String {
        description
    }

    /// An empty mirror, so that dumping a row does not print its words.
    public var customMirror: Mirror {
        Mirror(self, children: EmptyCollection<Mirror.Child>())
    }
}
