// SPDX-License-Identifier: Apache-2.0

import Foundation

/// What an open row of Glance shows: the places the agent reached the most, and a line for the rest (A3 §3).
public struct GlancePlaces: Sendable, Hashable {
    /// The places, in the caller's order.
    public let rows: [GlancePlaceRow]

    /// The line for the places that do not show, "11 more services in Agents", or `nil` when every place shows. It
    /// names no place.
    public let more: String?

    /// "Today", over the places of a session older than today, whose figures are of today alone; `nil` otherwise.
    public let period: String?

    /// Makes what an open row shows.
    public init(rows: [GlancePlaceRow], more: String? = nil, period: String? = nil) {
        self.rows = rows
        self.more = more
        self.period = period
    }

    /// Whether there is nothing to show of what was reached. "Today" alone is over nothing.
    var isEmpty: Bool {
        rows.isEmpty && more == nil
    }
}

/// One place an agent reached, in an open row of Glance: its name, what goes with it, and how much came and went.
///
/// A name can be a host or an address that Sight does not recognize, so it is untrusted text, drawn as it is. An amount
/// that is not known is `nil` and draws nothing, never a zero: where connections are only sampled no place has one.
///
/// Printing one shows nothing of its words.
public struct GlancePlaceRow: Sendable, Hashable {
    /// What it is called: a service, a host, an address, "This Mac" or "Not kept".
    public let title: ActivityCellText

    /// Whether the name is words, a host or an address, which picks its type.
    public let titleContent: NetworkRow.Content

    /// What goes with the name: a service's host, "github.com and 2 more", or "Not recognized" with a host.
    public let detail: ActivityCellText?

    /// Whether that is words, a host or an address.
    public let detailContent: NetworkRow.Content

    /// How much came from it, "38 MB" or "at least 3.0 MB", or `nil` when that is not known.
    public let received: String?

    /// How much went to it, as `received`.
    public let sent: String?

    /// Both amounts for VoiceOver, which sees no arrow: "received 38 MB and sent 120 KB". It is read only where an
    /// amount is drawn, and is `nil` where no place has one.
    public let spokenAmounts: String?

    /// Makes a row.
    public init(
        title: ActivityCellText,
        titleContent: NetworkRow.Content = .words,
        detail: ActivityCellText? = nil,
        detailContent: NetworkRow.Content = .words,
        received: String? = nil,
        sent: String? = nil,
        spokenAmounts: String?
    ) {
        self.title = title
        self.titleContent = titleContent
        self.detail = detail
        self.detailContent = detailContent
        self.received = received
        self.sent = sent
        self.spokenAmounts = spokenAmounts
    }
}

extension GlancePlaceRow: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// A placeholder. The words are never printed.
    public var description: String {
        "<place>"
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
