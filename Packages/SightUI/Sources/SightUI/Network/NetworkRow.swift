// SPDX-License-Identifier: Apache-2.0

import Foundation

/// One destination of the day as B9's ledger draws it (docs/engineering/views.md §15): the group it is in, its title
/// and the line beside or under it, who used it, how much data moved, when it was first seen and what the policy did
/// with it.
///
/// `SightUI` words nothing: `SightExplain` and `SightPresentation` make each row once, off the main actor, and the view
/// draws what it is given. Every word is a value, and every number arrives formatted. The title and the second line
/// are `ActivityCellText`, so each keeps the plain reading VoiceOver and the help tags use beside the text drawn; a
/// host, an address, a service's name or an owner is drawn as it is, never read as a localized key or as Markdown, and
/// never searched. Printing a row shows nothing of its words.
public struct NetworkRow: Sendable, Hashable, Identifiable {
    /// A row's identity while the ledger is shown, which a row that opens (a later piece) is held by. Opaque: it is
    /// never drawn, spoken, searched or written to a log, and it prints as nothing but its kind.
    public struct Identity: Sendable, Hashable, CustomStringConvertible, CustomDebugStringConvertible,
        CustomReflectable
    {
        /// The identity's text.
        public let rawValue: String

        /// Makes an identity.
        public init(_ rawValue: String) {
            self.rawValue = rawValue
        }

        /// A placeholder. The identity is never printed.
        public var description: String {
            "destination"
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

    /// How the row's title and second line are laid out.
    public enum Form: Sendable, Hashable, CaseIterable {
        /// A name and, after it on the same line, what follows it in `caption` and `ink-3`: a service and its owner,
        /// "This Mac" and "this Mac only" (B9: the recognized rows, `size-row`).
        case service
        /// A title over a second line: a host or an address Sight does not recognize over what it is, another
        /// account's connection over its address, a browser's "Not kept" over its explanation (B9: the Unrecognized
        /// rows, `size-row-2`).
        case place
    }

    /// What a line of the row is, which picks its type and the lines it takes.
    public enum Content: Sendable, Hashable, CaseIterable {
        /// Words: a service's name or owner, "This Mac", "Not kept", what an address is. Drawn in `body` (the title)
        /// or `caption` (the second line); on two lines at most, cut at their end.
        case words
        /// A host, observed text. Drawn in the data type; wrapped onto as many lines as it needs and never cut, and
        /// the row grows. A registrable domain can be as long as its registrant chose (a label up to 63 characters,
        /// and `SentenceName` shows a domain longer than 40 whole), so a cut at either end can fall inside it, and
        /// nothing here assumes `SightExplain` shortens a host.
        case host
        /// An address, written from its bytes (RFC 5952, in brackets with a port). Drawn in the data type; wrapped by
        /// character onto as many lines as it needs and never cut, since for another account's connection it is all
        /// the row says, and cutting either end loses the network or the host.
        case address
    }

    /// Who used the destination: the marks of the first of them and how many more there are, and how they read
    /// (B9: `.who`).
    public struct Users: Sendable, Hashable {
        /// The marks of the users the row was given, in the order they were first seen.
        public let actors: [ActivityLine.Actor]

        /// How many users there are besides those in `actors`, or at least are (`isAtLeast`).
        public let more: Int

        /// Whether there may be more users than `more` says: past the most a place lists, only that there are others
        /// is known. The count is then drawn "63+" in place of "+63".
        public let isAtLeast: Bool

        /// The users as VoiceOver and the help tag read them: "Claude Code, Cursor and Codex", "Claude Code, Cursor
        /// and 2 more", "Claude Code, Cursor, and at least 63 more".
        public let spoken: String

        /// Makes the users. A negative `more` is none, and with none there is nothing to be at least.
        public init(actors: [ActivityLine.Actor], more: Int = 0, isAtLeast: Bool = false, spoken: String) {
            self.actors = actors
            self.more = max(0, more)
            self.isAtLeast = isAtLeast && more > 0
            self.spoken = spoken
        }

        /// How many users there are in all, or at least are.
        public var total: Int {
            actors.count + more
        }

        /// The marks drawn and the number counted beside them. Up to `NetworkLayout.usedByMarks` users are drawn as
        /// marks; with more, one place less, and the rest are counted in "+2", or in "63+" where that many is the least
        /// there are (the column holds three marks).
        var shown: (marks: [ActivityLine.Actor], rest: Int) {
            let room = total <= NetworkLayout.usedByMarks ? total : NetworkLayout.usedByMarks - 1
            let marks = Array(actors.prefix(room))
            return (marks, total - marks.count)
        }
    }

    /// The row's identity.
    public let id: Identity

    /// The group the row is in, which the category column names on the group's first row.
    public let group: NetworkGroup

    /// How the title and the second line are laid out.
    public let form: Form

    /// The Service column's title: a service's name, a host, an address, "This Mac", "Another account on this Mac",
    /// "Not kept".
    public let title: ActivityCellText

    /// Whether the title is words or a host or an address.
    public let titleContent: Content

    /// What goes with the title: a service's owner ("Owner not known" is a value), what an address Sight does not
    /// recognize is ("It has no name." is a value), or another account's address alone.
    public let detail: ActivityCellText?

    /// Whether the second line is words or a host or an address.
    public let detailContent: Content

    /// Who used the destination.
    public let users: Users

    /// The Data today column.
    public let data: NetworkAmount

    /// The First seen column's words: "New today, 9:26 AM", "Seen before".
    public let firstSeen: String

    /// What the policy did, which picks the glyph and the color of the status.
    public let status: NetworkStatus

    /// The status's word: "In scope", "Stopped by you".
    public let statusText: String

    /// Makes a row.
    public init(
        id: Identity,
        group: NetworkGroup,
        form: Form,
        title: ActivityCellText,
        titleContent: Content = .words,
        detail: ActivityCellText?,
        detailContent: Content = .words,
        users: Users,
        data: NetworkAmount,
        firstSeen: String,
        status: NetworkStatus,
        statusText: String
    ) {
        self.id = id
        self.group = group
        self.form = form
        self.title = title
        self.titleContent = titleContent
        self.detail = detail
        self.detailContent = detailContent
        self.users = users
        self.data = data
        self.firstSeen = firstSeen
        self.status = status
        self.statusText = statusText
    }
}

extension NetworkRow: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// A placeholder. The words are never printed.
    public var description: String {
        "destination row"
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
