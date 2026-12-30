// SPDX-License-Identifier: Apache-2.0

import Foundation

/// One program of a day of addresses alone, with what it was connected to (views.md §15.9): its mark and name, how many
/// addresses there are and the newest of them, and when it was last seen connected.
///
/// `SightUI` words nothing: every word and every number arrives made, and what a row holds back is said by the words it
/// is given. Its names and addresses are `ActivityCellText`, drawn as they are and never read as a key or as Markdown.
public struct NetworkProgramRow: Sendable, Hashable, Identifiable {
    /// One place a program reached.
    public struct Line: Sendable, Hashable {
        /// The address, or the host or the service it is.
        public let text: ActivityCellText

        /// What it is, which picks its type and the lines it takes.
        public let content: NetworkRow.Content

        /// "On a private network", what the address alone says of itself, or `nil` where that is nothing.
        public let network: String?

        /// Makes a line.
        public init(text: ActivityCellText, content: NetworkRow.Content, network: String? = nil) {
            self.text = text
            self.content = content
            self.network = network
        }
    }

    /// The row's identity while the list is shown, which an open row is held by.
    public let id: NetworkRow.Identity

    /// Which mark stands before the name.
    public let actor: ActivityLine.Actor

    /// Its name.
    public let name: ActivityCellText

    /// Whether it is an app with an agent inside, which has the mark beside its name.
    public let hasAgentInside: Bool

    /// "38 addresses", or "Not kept", or `nil` for one address, which stands alone.
    public let title: String?

    /// The places the row has, each on a line of its own.
    public let lines: [Line]

    /// How many of `lines` show while the row is closed.
    public let linesWhenClosed: Int

    /// "36 more addresses", or `nil` for a row that shows every place and does not open.
    public let moreWhenClosed: String?

    /// "2,900 more addresses", under the lines of an open row that has more than it lists, or `nil`.
    public let moreWhenOpened: String?

    /// What is said of the places, a line each: of those that are not kept, and that some may be an app's own agent's.
    public let notes: [String]

    /// "Now", or a time.
    public let lastSeen: String

    /// Makes a row.
    public init(
        id: NetworkRow.Identity,
        actor: ActivityLine.Actor,
        name: ActivityCellText,
        hasAgentInside: Bool = false,
        title: String? = nil,
        lines: [Line] = [],
        linesWhenClosed: Int? = nil,
        moreWhenClosed: String? = nil,
        moreWhenOpened: String? = nil,
        notes: [String] = [],
        lastSeen: String
    ) {
        self.id = id
        self.actor = actor
        self.name = name
        self.hasAgentInside = hasAgentInside
        self.title = title
        self.lines = lines
        self.linesWhenClosed = min(max(0, linesWhenClosed ?? lines.count), lines.count)
        self.moreWhenClosed = moreWhenClosed
        self.moreWhenOpened = moreWhenOpened
        self.notes = notes
        self.lastSeen = lastSeen
    }

    /// Whether the row opens: it has lines that do not show while it is closed.
    var isExpandable: Bool {
        linesWhenClosed < lines.count
    }
}

/// The last row of a list by program: what never left this Mac, and which programs that was.
public struct NetworkThisMacRow: Sendable, Hashable {
    /// "This Mac only".
    public let title: String

    /// "Claude Code, Mail, and 3 more".
    public let users: ActivityCellText

    /// "Connected to a program on this Mac: Claude Code, Mail, and 3 more.", which VoiceOver reads in place of the
    /// names, since they stand in the column of addresses.
    public let spoken: String

    /// "Now", or a time.
    public let lastSeen: String

    /// Makes the row.
    public init(title: String, users: ActivityCellText, spoken: String, lastSeen: String) {
        self.title = title
        self.users = users
        self.spoken = spoken
        self.lastSeen = lastSeen
    }
}

/// The rows of a day shown by program (views.md §15.9), in the order they are given, and this Mac's under them.
///
/// A row whose identity an earlier row already has is left out, as in `NetworkLedger`.
public struct NetworkPrograms: Sendable, Hashable {
    /// The programs, in the order drawn.
    public let rows: [NetworkProgramRow]

    /// The row of what never left this Mac, or `nil` when nothing connected to it.
    public let thisMac: NetworkThisMacRow?

    /// How many of the rows given were left out because an earlier row had their identity.
    public let omitted: Int

    /// Makes the rows of a list.
    public init(rows: [NetworkProgramRow], thisMac: NetworkThisMacRow? = nil) {
        var seen = Set<NetworkRow.Identity>()
        let kept = rows.filter { seen.insert($0.id).inserted }
        self.rows = kept
        self.thisMac = thisMac
        omitted = rows.count - kept.count
    }
}
