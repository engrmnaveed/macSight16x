// SPDX-License-Identifier: Apache-2.0

/// One labelled fact of the connection inspector (B10): "PID" and "48213".
///
/// Names stand in its sentences with their spans, as in every sentence, so a view draws each in its own style and
/// VoiceOver hears the plain reading. Printing one gives placeholders.
public struct InspectorField: Sendable, Hashable, Identifiable {
    /// Which fact it is.
    public enum Fact: Sendable, Hashable, CaseIterable {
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
    }

    /// One line of the value, with the smaller line under it if there is one.
    public struct Line: Sendable, Hashable {
        /// What the line says.
        public let text: Sentence

        /// What stands under it, or `nil` when nothing does.
        public let note: Sentence?

        /// Whether the line says a fact. False for the words that stand where one is missing ("Not known", "Not kept",
        /// "Name not shown"), so that a view can draw them quieter without reading them.
        public let isKnown: Bool

        init(_ text: String, note: String? = nil, isKnown: Bool = true) {
            self.text = Sentence(body: text)
            self.note = note.map { Sentence(body: $0) }
            self.isKnown = isKnown
        }

        /// The same line with a note under it.
        func with(note: String) -> Line {
            Line(text: text, note: Sentence(body: note), isKnown: isKnown)
        }

        private init(text: Sentence, note: Sentence?, isKnown: Bool) {
            self.text = text
            self.note = note
            self.isKnown = isKnown
        }

        /// "Not known": what stands where Sight does not have a fact, never an empty line and never a zero.
        static func notKnown(note: String? = nil) -> Line {
            Line(RowKey.notKnown.text(), note: note, isKnown: false)
        }

        /// "Not kept": what stands for where a connection went when that is not kept (`../decisions.md` #98).
        static var notKept: Line {
            Line(RowKey.notKept.text(), isKnown: false)
        }
    }

    /// Which fact it is.
    public let id: Fact

    /// Its value, a line or more: a parent chain has a line for each process.
    public let lines: [Line]

    init(_ id: Fact, _ lines: Line...) {
        self.init(id, lines)
    }

    init(_ id: Fact, _ lines: [Line]) {
        self.id = id
        self.lines = lines
    }

    /// Its label: "Parent chain".
    public var label: String {
        key.text()
    }

    /// What its "?" explains, or `nil` for a field B10 draws none beside.
    public var help: InspectorHelp? {
        switch id {
        case .process: .process
        case .pid: .pid
        case .signedBy: .signedBy
        case .parentChain: .parentChain
        case .host: .host
        case .nameFrom: .nameFrom
        case .addressAndPort: .addressAndPort
        case .owner: .owner
        case .firstSeen: .firstSeen
        case .actor, .session, .category, .sent, .received, .heldFor: nil
        }
    }

    private var key: InspectorLabelKey {
        switch id {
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
