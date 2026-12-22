// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The list beside the connection inspector (B10; views.md §15.8): whose or which connections it lists, and the
/// connections, newest first.
///
/// It is a query's answer with a limit, never a day loaded whole; where the limit left some out, `isCut` says so and
/// the list says it too, so that a list that ends is not read as all there was. Printing one shows its size alone.
public struct ConnectionList: Sendable, Hashable {
    /// What the connections have in common, as a chip beside the heading (B10: "Claude Code", "acme-api").
    public struct Chip: Sendable, Hashable {
        /// The mark in the chip: a spark for an agent and a loop for a bot, on the accent's soft color; none for
        /// anything else.
        public let actor: ActivityLine.Actor?

        /// The chip's words, made in `caption`.
        public let text: ActivityCellText

        /// Makes a chip.
        public init(actor: ActivityLine.Actor? = nil, text: ActivityCellText) {
            self.actor = actor
            self.text = text
        }

        /// Whether the chip is an agent's or a bot's, the only ones drawn in the accent.
        var isAgent: Bool {
            actor == .agent || actor == .bot
        }
    }

    /// What the connections have in common.
    public let chips: [Chip]

    /// The connections, newest first.
    public let items: [ConnectionListItem]

    /// Whether there were more than the list holds, so that only the newest are in it.
    public let isCut: Bool

    /// The moment the list was made at, which the day under a time is told against.
    public let now: Date

    /// Makes a list. The items are kept in the order given.
    public init(chips: [Chip], items: [ConnectionListItem], isCut: Bool = false, now: Date) {
        self.chips = chips
        self.items = items
        self.isCut = isCut
        self.now = now
    }
}

extension ConnectionList: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// How many connections it holds, and nothing they say.
    public var description: String {
        "\(items.count) connections"
    }

    /// How many connections it holds, and nothing they say.
    public var debugDescription: String {
        description
    }

    /// An empty mirror, so that dumping a list does not print its words.
    public var customMirror: Mirror {
        Mirror(self, children: EmptyCollection<Mirror.Child>())
    }
}
