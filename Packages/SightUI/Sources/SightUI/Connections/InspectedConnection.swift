// SPDX-License-Identifier: Apache-2.0

/// Everything the connection inspector's pane draws of one connection without capture (B10; views.md §15.8): the path
/// diagram, the one-sentence summary, and the facts of Who, Where and How much.
///
/// It is `SightExplain`'s `InspectorContent` as `SightUI` sees it, made once by `SightPresentation`, off the main
/// actor. It carries the identity of the connection it is about, so that the pane never draws one connection's facts
/// beside another that is selected (`ConnectionSelection.shown`). Printing one shows nothing of its words.
public struct InspectedConnection: Sendable, Hashable, Identifiable {
    /// The connection's identity, the one its row in the list has.
    public let id: ConnectionListItem.Identity

    /// The path diagram.
    public let path: ConnectionPath

    /// What happened, in a sentence, made in `body`.
    public let summary: ActivityCellText

    /// The facts of Who.
    public let who: InspectedFacts

    /// The facts of Where.
    public let place: InspectedFacts

    /// The facts of How much.
    public let amount: InspectedFacts

    /// The last line of How much: what Sight does not show.
    public let closing: String

    /// Makes the pane's content.
    public init(
        id: ConnectionListItem.Identity,
        path: ConnectionPath,
        summary: ActivityCellText,
        who: InspectedFacts,
        place: InspectedFacts,
        amount: InspectedFacts,
        closing: String
    ) {
        self.id = id
        self.path = path
        self.summary = summary
        self.who = who
        self.place = place
        self.amount = amount
        self.closing = closing
    }

    /// Every fact, in the order VoiceOver reads them.
    var facts: [InspectedFact] {
        who.facts + place.facts + amount.facts
    }

    /// The facts that have a "?".
    var explained: Set<InspectedFact.Kind> {
        Set(facts.filter { $0.help != nil }.map(\.id))
    }
}

extension InspectedConnection: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// A placeholder. The words are never printed.
    public var description: String {
        "inspected connection"
    }

    /// A placeholder. The words are never printed.
    public var debugDescription: String {
        description
    }

    /// An empty mirror, so that dumping it does not print its words.
    public var customMirror: Mirror {
        Mirror(self, children: EmptyCollection<Mirror.Child>())
    }
}
