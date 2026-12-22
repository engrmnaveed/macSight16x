// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// One connection in the list beside the connection inspector (B10; docs/engineering/views.md §15.8): when it was
/// first seen, the far end, and what the policy did with it.
///
/// `SightUI` words nothing: `SightPresentation` makes each item once, off the main actor. Printing one shows nothing of
/// its words.
public struct ConnectionListItem: Sendable, Hashable, Identifiable {
    /// A connection's identity while the list is shown, which the selection is held by. Opaque: it is never drawn,
    /// spoken or written to a log, and it prints as nothing but its kind.
    public struct Identity: Sendable, Hashable, CustomStringConvertible, CustomDebugStringConvertible,
        CustomReflectable
    {
        /// The connection's own identifier.
        public let rawValue: UUID

        /// Makes an identity.
        public init(_ rawValue: UUID) {
            self.rawValue = rawValue
        }

        /// A placeholder. The identity is never printed.
        public var description: String {
            "connection"
        }

        /// A placeholder. The identity is never printed.
        public var debugDescription: String {
            description
        }

        /// An empty mirror, so that dumping an identity does not print it.
        public var customMirror: Mirror {
            Mirror(self, children: EmptyCollection<Mirror.Child>())
        }
    }

    /// The connection's identity.
    public let id: Identity

    /// When the connection was first seen.
    public let time: Date

    /// The far end: a host, an address where there is no name to show, or words ("This Mac"). Made in `data-small`,
    /// or in `caption` for words.
    public let remote: ActivityCellText

    /// Whether the far end is words, a host or an address. A host and an address are observed text and are never cut.
    public let remoteContent: NetworkRow.Content

    /// What the policy did with the connection, which picks the glyph.
    public let verdict: ActivityTableRow.Verdict

    /// The verdict's words.
    public let verdictText: String

    /// Makes an item.
    public init(
        id: Identity,
        time: Date,
        remote: ActivityCellText,
        remoteContent: NetworkRow.Content,
        verdict: ActivityTableRow.Verdict,
        verdictText: String
    ) {
        self.id = id
        self.time = time
        self.remote = remote
        self.remoteContent = remoteContent
        self.verdict = verdict
        self.verdictText = verdictText
    }

    /// The type the far end is made and drawn in: `data-small` for a host or an address (B10: `.t-data-s`), `caption`
    /// for words, which take the text style.
    public static func style(_ content: NetworkRow.Content) -> ActivityCellText.Style {
        content == .words ? .caption : .dataSmall
    }

    /// The time as the Time column shows it, through the formatter: the clock time with its seconds ("9:40:07 AM").
    public func shownTime(formatter: SightFormatter) -> String {
        formatter.clockTimeWithSeconds(time)
    }

    /// The day the connection falls on, beneath its time, when it is not the day of `now`; `nil` on the day of `now`.
    public func shownDay(now: Date, formatter: SightFormatter) -> String? {
        formatter.calendar.isDate(time, inSameDayAs: now) ? nil : formatter.day(time, now: now)
    }
}

extension ConnectionListItem: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// A placeholder. The words are never printed.
    public var description: String {
        "connection row"
    }

    /// A placeholder. The words are never printed.
    public var debugDescription: String {
        description
    }

    /// An empty mirror, so that dumping an item does not print its words.
    public var customMirror: Mirror {
        Mirror(self, children: EmptyCollection<Mirror.Child>())
    }
}
