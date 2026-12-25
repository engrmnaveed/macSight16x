// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// The addresses a line of the timeline stands for, which it opens to (views.md §12.4, §13.8): "Claude Code was
/// connected to 13 addresses.", then each of them with when it was seen.
///
/// As the line itself, it is made where it is worded, and the view draws what it is given: the addresses in their
/// order, up to a limit, and in words how many more there are. Printing one shows no address.
public struct ActivityAddresses: Sendable, Hashable {
    /// One address, and when the line's program was seen connected to it.
    public struct Address: Sendable, Hashable {
        /// The address as text, made from its bytes alone.
        public let text: String

        /// When a connection to it was first seen.
        public let first: Date

        /// When one was last seen, or `nil` while one is open.
        public let last: Date?

        /// Makes an address.
        public init(text: String, first: Date, last: Date?) {
            self.text = text
            self.first = first
            self.last = last
        }
    }

    /// The addresses in the order they are drawn in, the one first seen last at the top.
    public let listed: [Address]

    /// How many there are besides, in words ("150 more addresses"), or `nil` where every one is listed.
    public let more: String?

    /// Makes a line's addresses.
    public init(listed: [Address], more: String?) {
        self.listed = listed
        self.more = more
    }
}

extension ActivityAddresses.Address {
    /// When it was seen, as its row shows it: "9:14 AM" where the first and the last time read the same, "between
    /// 9:25 AM and 9:57 AM", and "since 9:30 AM" while it is open. A first time on an earlier day than the last, or
    /// than now while it is open, says the day, as the line of a gap does; otherwise the line's group names it.
    func shownTime(now: Date, formatter: SightFormatter) -> String {
        let from = formatter.calendar.isDate(first, inSameDayAs: last ?? now)
            ? formatter.clockTime(first)
            : ChartText.moment(first, now: now, formatter: formatter)
        guard let last else { return ActivityText.since(from) }
        let to = formatter.clockTime(last)
        return from == to ? from : ActivityText.between(from, and: to)
    }
}

extension ActivityAddresses: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// How many are listed. No address is ever printed.
    public var description: String {
        "\(listed.count) addresses"
    }

    /// How many are listed. No address is ever printed.
    public var debugDescription: String {
        description
    }

    /// An empty mirror, so that dumping it does not print an address.
    public var customMirror: Mirror {
        Mirror(self, children: EmptyCollection<Mirror.Child>())
    }
}

extension ActivityAddresses.Address: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// A placeholder. The address is never printed.
    public var description: String {
        "<address>"
    }

    /// A placeholder. The address is never printed.
    public var debugDescription: String {
        description
    }

    /// An empty mirror, so that dumping it does not print the address.
    public var customMirror: Mirror {
        Mirror(self, children: EmptyCollection<Mirror.Child>())
    }
}
