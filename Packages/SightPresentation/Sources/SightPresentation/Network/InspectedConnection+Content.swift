// SPDX-License-Identifier: Apache-2.0

import SightExplain
import SightUI

public extension InspectedConnection {
    /// What the inspector's pane draws of the connection `id` (B10; views.md §15.8), from what `SightExplain` says of
    /// it. Made off the main actor.
    ///
    /// Every word, and whether each stands for a fact, is the content's. Decided here is only the type each is set in,
    /// from which fact it is and whether it holds a name, never from what it says.
    init(_ content: InspectorContent, id: ConnectionListItem.Identity) {
        self.init(
            id: id,
            path: ConnectionPath(content),
            summary: ActivityCellText(content.summary),
            who: InspectedFacts(.who, of: content),
            place: InspectedFacts(.place, of: content),
            amount: InspectedFacts(.amount, of: content),
            closing: InspectorFields.closing
        )
    }
}

extension ConnectionPath {
    /// The path diagram, with the actor's mark, or none for another account's connection.
    init(_ content: InspectorContent) {
        let path = content.path
        self.init(
            mark: content.actorKind.map(ActivityLine.Actor.init),
            actor: Node(path.actor, isActor: true),
            process: path.process.map { Node($0) },
            host: Node(path.host, isWords: !path.host.title.holdsName),
            address: Node(path.address),
            verdict: ActivityTableRow.Verdict(path.verdict),
            verdictText: path.verdict.text
        )
    }
}

extension ConnectionPath.Node {
    /// A node in its type. Words that stand where a fact is missing are words, whatever the node is.
    init(_ node: InspectorPath.Node, isActor: Bool = false, isWords: Bool = false) {
        let style = Self.style(isActor: isActor, isWords: isWords || !node.isKnown)
        self.init(
            ActivityCellText(node.title, style: style),
            style: style,
            caption: node.caption.map { ActivityCellText($0, style: .caption) },
            isKnown: node.isKnown
        )
    }
}

extension InspectedFacts {
    /// The facts under one heading.
    init(_ section: InspectorFields.Section, of content: InspectorContent) {
        self.init(title: section.title, facts: content.fields[section].map { InspectedFact($0, of: content) })
    }
}

extension InspectedFact {
    /// A fact with its label, its lines, its mark and its "?".
    init(_ field: InspectorField, of content: InspectorContent) {
        let kind = Kind(field.id)
        self.init(
            kind,
            label: field.label,
            lines: field.lines.map { line in
                let style = kind.style(isKnown: line.isKnown, isName: line.text.holdsName)
                return Line(
                    ActivityCellText(line.text, style: style),
                    style: style,
                    note: line.note.map { ActivityCellText($0, style: .caption) },
                    isKnown: line.isKnown
                )
            },
            mark: Mark(kind, of: content),
            help: field.help.map { ActivityExplanation(name: $0.question, text: $0.answer) }
        )
    }
}

extension InspectedFact.Kind {
    /// The fact a field is.
    init(_ fact: InspectorField.Fact) { // swiftlint:disable:this cyclomatic_complexity
        self = switch fact {
        case .actor: .actor
        case .session: .session
        case .process: .process
        case .pid: .pid
        case .signedBy: .signedBy
        case .parentChain: .parentChain
        case .host: .host
        case .nameFrom: .nameFrom
        case .addressAndPort: .addressAndPort
        case .owner: .owner
        case .category: .category
        case .firstSeen: .firstSeen
        case .sent: .sent
        case .received: .received
        case .heldFor: .heldFor
        }
    }
}

extension InspectedFact.Mark {
    /// The mark beside a fact, or `nil`: the chip of an agent or a bot beside the actor, and the dashed circle beside
    /// a category that is not recognized. A possible agent has no chip, since it is not an agent until the person says
    /// so.
    init?(_ kind: InspectedFact.Kind, of content: InspectorContent) {
        switch (kind, content.actorKind) {
        case (.actor, .agent?): self = .agent
        case (.actor, .bot?): self = .bot
        case (.category, _) where content.isUnrecognized: self = .unrecognized
        default: return nil
        }
    }
}

extension Sentence {
    /// Whether the sentence holds a name, by the places its reading gives, never by its text.
    var holdsName: Bool {
        !reading(.styled).names.isEmpty
    }
}
