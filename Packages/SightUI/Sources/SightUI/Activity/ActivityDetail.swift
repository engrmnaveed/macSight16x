// SPDX-License-Identifier: Apache-2.0

import Foundation

/// What the detail strip shows for a selected 4× row (B4, "Selected event"; views.md §13.11, §13.12): the event's
/// sentence and the fields `SightExplain`'s `DetailFields` and `EventRow` make, Who, Account, Tool, Host, Port and
/// First seen. The strip's Sent, Received and Verdict are the row's own cells.
///
/// `SightUI` words nothing: `SightPresentation` makes it with the row, once, off the main actor, and the strip draws
/// each value as it is given. A value that is not known reads in the words `SightExplain` gives for it ("Not known"),
/// never as an empty place or a zero; a field that has no value at all (a Tool when the actor's own program made the
/// connections, a Host when the address alone named the service, a Port that is not known, an Account that is the
/// person's own, and for an event that is not a connection everything but Who) is not drawn.
///
/// Printing one shows nothing of its words.
public struct ActivityDetail: Sendable, Hashable {
    /// The event's sentence: the burst's own sentence at 1×, with its lead word and its names, as a line of the
    /// timeline draws it.
    public let sentence: ActivityLine

    /// Who: the actor as the Actor column names it, then the project of its session when known ("Claude Code ·
    /// acme-api").
    public let who: ActivityCellText

    /// Account: "Another account on this Mac" for a connection another account's program made; `nil` for the
    /// person's own.
    public let account: ActivityCellText?

    /// Tool: the program that made the connections ("npx", "npx and 1 more", "Not named · 3 connections", "Not
    /// known"), or `nil` when the actor's own program made them all.
    public let tool: ActivityCellText?

    /// Host: the destination's host or address, as the Destination cell shows it beneath its title, in `data`; `nil`
    /// when the address alone named the service.
    public let host: ActivityCellText?

    /// Port: the port on the far end as the formatter writes it ("443"), or `nil` when it is not known; never "0".
    public let port: String?

    /// First seen: "New · first seen 9:26 AM", "Seen before" or "Not known"; `nil` for an event that is not a
    /// connection.
    public let firstSeen: String?

    /// Makes a strip's words. Isolated to no actor, so it is made where the row is.
    public init(
        sentence: ActivityLine,
        who: ActivityCellText,
        account: ActivityCellText? = nil,
        tool: ActivityCellText? = nil,
        host: ActivityCellText? = nil,
        port: String? = nil,
        firstSeen: String? = nil
    ) {
        self.sentence = sentence
        self.who = who
        self.account = account
        self.tool = tool
        self.host = host
        self.port = port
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
