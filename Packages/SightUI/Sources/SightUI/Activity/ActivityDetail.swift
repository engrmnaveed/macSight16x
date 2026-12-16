// SPDX-License-Identifier: Apache-2.0

import Foundation

/// What the detail strip shows for a selected 4× row (B4, "Selected event"; views.md §13.11): the event's sentence and
/// the fields `SightExplain`'s `DetailFields` makes, Who, Tool, Host and First seen. The strip's Sent, Received and
/// Verdict are the row's own cells.
///
/// `SightUI` words nothing: `SightPresentation` makes it with the row, once, off the main actor, and the strip draws
/// each value as it is given. A value that is not known reads in the words `SightExplain` gives for it ("Not known"),
/// never as an empty place or a zero; a field that has no value at all (a Tool when the actor's own program made the
/// connections, a Host when the address alone named the service) is not drawn.
///
/// Printing one shows nothing of its words.
public struct ActivityDetail: Sendable, Hashable {
    /// The event's sentence: the burst's own sentence at 1×, with its lead word and its names, as a line of the
    /// timeline draws it.
    public let sentence: ActivityLine

    /// Who: the actor as the Actor column names it, then the project of its session when known ("Claude Code ·
    /// acme-api").
    public let who: ActivityCellText

    /// Tool: the program that made the connections ("npx", "npx and 1 more", "Not named · 3 connections", "Not
    /// known"), or `nil` when the actor's own program made them all.
    public let tool: ActivityCellText?

    /// Host: the destination's host or address, as the Destination cell shows it beneath its title, in `data`; `nil`
    /// when the address alone named the service.
    public let host: ActivityCellText?

    /// First seen: "New · first seen 9:26 AM", "Seen before" or "Not known".
    public let firstSeen: String

    /// Makes a strip's words. Isolated to no actor, so it is made where the row is.
    public init(
        sentence: ActivityLine,
        who: ActivityCellText,
        tool: ActivityCellText?,
        host: ActivityCellText?,
        firstSeen: String
    ) {
        self.sentence = sentence
        self.who = who
        self.tool = tool
        self.host = host
        self.firstSeen = firstSeen
    }
}

extension ActivityDetail: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// A placeholder. The words are never printed.
    public var description: String {
        "<detail>"
    }

    /// A placeholder. The words are never printed.
    public var debugDescription: String {
        description
    }

    /// An empty mirror, so that dumping a strip's words does not print them.
    public var customMirror: Mirror {
        Mirror(self, children: EmptyCollection<Mirror.Child>())
    }
}
