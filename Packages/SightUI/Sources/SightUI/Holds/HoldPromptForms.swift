// SPDX-License-Identifier: Apache-2.0

/// Everything that can come to stand where the hold prompt's sentence and its answers stand, for as long as one hold
/// waits (`SightExplain`'s `HoldText.Forms` as `SightUI` sees it; views.md §12.13).
///
/// The program that is held changes these when it opens and closes connections. The view keeps the room of the largest
/// of each from the first drawing on, and the place of an answer that is not offered now, so nothing the program does
/// moves an answer under the pointer.
public struct HoldPromptForms: Sendable, Hashable {
    /// What can come to stand in the place of one answer.
    public struct Answer: Sendable, Hashable {
        /// Which answer it is.
        public let answer: HoldPromptContent.Answer

        /// Its label, made in `body`.
        public let label: ActivityCellText

        /// Everything it can say it does, each made in `caption`.
        public let consequences: [ActivityCellText]

        /// Makes an answer's forms.
        public init(
            _ answer: HoldPromptContent.Answer,
            label: ActivityCellText,
            consequences: [ActivityCellText]
        ) {
            self.answer = answer
            self.label = label
            self.consequences = consequences
        }
    }

    /// Every sentence, each made in `title`.
    public let sentences: [ActivityCellText]

    /// Every answer drawn at full width that the hold can offer, in the order drawn.
    public let answers: [Answer]

    /// Makes a hold's forms.
    public init(sentences: [ActivityCellText], answers: [Answer]) {
        self.sentences = sentences
        self.answers = answers
    }

    /// The places the answers stand in. An answer with no form here is drawn all the same, after the others: whoever
    /// made the forms left it out, and a person must not lose an answer by it.
    func places(for choices: [HoldPromptContent.Choice]) -> [Answer] {
        answers + choices.filter { choice in !answers.contains { $0.answer == choice.answer } }
            .map { Answer($0.answer, label: $0.label, consequences: []) }
    }
}

extension HoldPromptForms: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// A placeholder. The words are never printed.
    public var description: String {
        "hold prompt forms"
    }

    /// A placeholder. The words are never printed.
    public var debugDescription: String {
        description
    }

    /// An empty mirror, so that dumping them does not print their words.
    public var customMirror: Mirror {
        Mirror(self, children: EmptyCollection<Mirror.Child>())
    }
}
