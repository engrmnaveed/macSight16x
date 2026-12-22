// SPDX-License-Identifier: Apache-2.0

/// The path diagram at the top of the connection inspector as the view draws it (B10; views.md §15.8): the actor, the
/// process, the host, and the address and port, with the policy's word on the line before the address.
///
/// It is `SightExplain`'s `InspectorPath` as `SightUI` sees it.
public struct ConnectionPath: Sendable, Hashable {
    /// One node: what it names over a smaller line.
    public struct Node: Sendable, Hashable {
        /// What the node names: "curl".
        public let title: ActivityCellText

        /// The type `title` was made in.
        public let style: ActivityCellText.Style

        /// What stands beneath it, made in `caption`: "PID 48213", or `nil`.
        public let caption: ActivityCellText?

        /// Whether the title says a fact. False for "Not known" and the like, which are drawn quieter.
        public let isKnown: Bool

        /// Makes a node.
        public init(
            _ title: ActivityCellText,
            style: ActivityCellText.Style,
            caption: ActivityCellText? = nil,
            isKnown: Bool = true
        ) {
            self.title = title
            self.style = style
            self.caption = caption
            self.isKnown = isKnown
        }

        /// The type a node's title is made and drawn in: `caption` for the actor and for words (B10's first node),
        /// `data-small` for a program, a host and an address (B10: `.t-data-s`).
        public static func style(isActor: Bool, isWords: Bool) -> ActivityCellText.Style {
            isActor || isWords ? .caption : .dataSmall
        }
    }

    /// The mark before the actor's name, or `nil` for another account's connection, which has none: a mark would say
    /// more than is shown of it.
    public let mark: ActivityLine.Actor?

    /// Who made the connection.
    public let actor: Node

    /// The process that made it, or `nil` for another account's connection.
    public let process: Node?

    /// The host.
    public let host: Node

    /// The address and port.
    public let address: Node

    /// What the policy did with the connection, which picks the line's color and glyph.
    public let verdict: ActivityTableRow.Verdict

    /// The verdict's words.
    public let verdictText: String

    /// Makes a diagram.
    public init(
        mark: ActivityLine.Actor?,
        actor: Node,
        process: Node?,
        host: Node,
        address: Node,
        verdict: ActivityTableRow.Verdict,
        verdictText: String
    ) {
        self.mark = mark
        self.actor = actor
        self.process = process
        self.host = host
        self.address = address
        self.verdict = verdict
        self.verdictText = verdictText
    }
}

extension ConnectionPath: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// A placeholder. The words are never printed.
    public var description: String {
        "connection path"
    }

    /// A placeholder. The words are never printed.
    public var debugDescription: String {
        description
    }

    /// An empty mirror, so that dumping a diagram does not print its words.
    public var customMirror: Mirror {
        Mirror(self, children: EmptyCollection<Mirror.Child>())
    }
}
