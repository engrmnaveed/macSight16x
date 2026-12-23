// SPDX-License-Identifier: Apache-2.0

import SightPolicy

public extension HoldText {
    /// What can come to stand where the sentence and the answers stand, for as long as the hold waits.
    ///
    /// The program that is held changes these when it opens and closes connections, and when it exits. A view keeps the
    /// room of the largest of them from the first drawing on, and the place of an answer that is not offered now. So
    /// nothing the program does moves an answer under the pointer (`docs/engineering/views.md` §12.12). Who opened the
    /// flows, where they go and why they were held stay what they were when the first was held.
    ///
    /// Amounts and counts are there with the most digits they can have, so each form takes at least as much room as
    /// what it stands for.
    struct Forms: Sendable, Hashable {
        /// Every sentence.
        public let sentences: [Sentence]

        /// Every answer drawn at full width that this hold can offer, in the order they are listed. Allow once is
        /// always among them: it goes when every connection closes, and comes back with the next.
        public let answers: [AnswerForms]
    }

    /// What can come to stand in the place of one answer.
    struct AnswerForms: Sendable, Hashable {
        /// Which answer it is.
        public let choice: HoldChoice

        /// "Allow once".
        public let label: Sentence

        /// Everything the answer can say it does.
        public let consequences: [Sentence]
    }
}
