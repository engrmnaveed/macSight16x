// SPDX-License-Identifier: Apache-2.0

/// One labelled fact of the connection inspector as the view draws it (B10: `.kv`; views.md §15.8): "PID" and "48213".
///
/// It is `SightExplain`'s `InspectorField` as `SightUI` sees it: every word is given, and the view reads none of them.
/// What a line is, a fact or the words that stand where one is missing, comes with it (`Line.isKnown`).
public struct InspectedFact: Sendable, Hashable, Identifiable {
    /// Which fact it is, in the frame's order.
    public enum Kind: Sendable, Hashable, CaseIterable {
        case actor
        case session
        case process
        case pid
        case signedBy
        case parentChain
        case host
        case nameFrom
        case addressAndPort
        case owner
        case category
        case firstSeen
        case sent
        case received
        case heldFor

        /// The type a line of this fact is made and drawn in (B10: `.t-body`, `.t-data`, `.t-data-s`, `.t-caption`).
        ///
        /// Words that stand where a fact is missing take `body`, as the frame's Owner does ("Not known"), and so does
        /// a host that is words and no name ("This Mac"): a word takes the text style.
        public func style(isKnown: Bool, isName: Bool) -> ActivityCellText.Style {
            guard isKnown else { return .body }
            return switch self {
            case .actor, .session, .signedBy, .owner, .category: .body
            case .host: isName ? .data : .body
            case .process, .pid, .addressAndPort, .firstSeen, .sent, .received, .heldFor: .data
            case .parentChain: .dataSmall
            case .nameFrom: .caption
            }
        }
    }

    /// One line of the value, with the smaller line under it if there is one.
    public struct Line: Sendable, Hashable {
        /// What the line says.
        public let text: ActivityCellText

        /// The type `text` was made in, which the words around a name are drawn in.
        public let style: ActivityCellText.Style

        /// What stands under it, made in `caption`, or `nil`.
        public let note: ActivityCellText?

        /// Whether the line says a fact. False for the words that stand where one is missing, which are drawn quieter.
        public let isKnown: Bool

        /// Makes a line.
        public init(
            _ text: ActivityCellText,
            style: ActivityCellText.Style,
            note: ActivityCellText? = nil,
            isKnown: Bool = true
        ) {
            self.text = text
            self.style = style
            self.note = note
            self.isKnown = isKnown
        }
    }

    /// What is drawn beside a value to say what kind of thing it is.
    public enum Mark: Sendable, Hashable {
        /// The chip after the actor's name: "Agent" with a spark, "Bot" with a loop (B10: `.chip.agent`).
        case agent
        case bot
        /// The dashed circle before "Unrecognized" (B10: `.g.unk`).
        case unrecognized
    }

    /// Which fact it is.
    public let id: Kind

    /// Its label: "Parent chain".
    public let label: String

    /// Its value, a line or more.
    public let lines: [Line]

    /// What is drawn beside the value, or `nil`.
    public let mark: Mark?

    /// What its "?" asks and answers, or `nil` for a fact that has none.
    public let help: ActivityExplanation?

    /// Makes a fact.
    public init(_ id: Kind, label: String, lines: [Line], mark: Mark? = nil, help: ActivityExplanation? = nil) {
        self.id = id
        self.label = label
        self.lines = lines
        self.mark = mark
        self.help = help
    }
}

/// The facts under one heading of the connection inspector (B10: Who, Where, How much).
public struct InspectedFacts: Sendable, Hashable {
    /// The heading: "Who".
    public let title: String

    /// The facts, in the order drawn.
    public let facts: [InspectedFact]

    /// Makes a section.
    public init(title: String, facts: [InspectedFact]) {
        self.title = title
        self.facts = facts
    }
}

extension InspectedFact: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// Which fact it is, never what it says.
    public var description: String {
        "fact \(id)"
    }

    /// Which fact it is, never what it says.
    public var debugDescription: String {
        description
    }

    /// An empty mirror, so that dumping a fact does not print what it says.
    public var customMirror: Mirror {
        Mirror(self, children: EmptyCollection<Mirror.Child>())
    }
}
