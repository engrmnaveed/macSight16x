// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightPolicy

/// Everything that can come to stand where the sentence and the answers stand, while one hold waits.
extension HoldWording {
    /// They are the same whatever joined, closed or exited so far, so room that is kept for them is right from the
    /// start.
    var forms: HoldText.Forms {
        let wordings = beforeAndAfterExit
        var answers = [
            form(.keepStopped, .keepStopped, wordings.flatMap(\.everyKeepStopped)),
            form(.allowOnce, .allowOnce, everyAllowOnce),
        ]
        if prompt.choices.contains(.allowForSession) {
            answers.append(form(.allowForSession, .allowForSession, wordings.map(\.allowForSession)))
        }
        return HoldText.Forms(sentences: everySentence, answers: answers)
    }

    /// The place of one answer, with each line it can have once.
    private func form(
        _ choice: HoldChoice,
        _ label: HoldAnswerKey,
        _ consequences: [String]
    ) -> HoldText.AnswerForms {
        var said: Set<String> = []
        return HoldText.AnswerForms(
            choice: choice,
            label: Sentence(body: label.text()),
            consequences: consequences.filter { said.insert($0).inserted }.map { Sentence(body: $0) }
        )
    }

    /// The same wording before the root of the subject's session exits, and after.
    private var beforeAndAfterExit: [HoldWording] {
        [false, true].map { hasSinceExited in
            HoldWording(
                facts: facts.with(hasSinceExited: hasSinceExited),
                compiler: compiler, knowledgeBase: knowledgeBase, context: context
            )
        }
    }

    /// The sentence with no amount, and with the longest one there is.
    private var everySentence: [Sentence] {
        guard isUnderWay else { return [sentence] }
        return [sentence(amount: ConnectionPhrase.data.text()), sentence(amount: formatter.byteSize(999))]
    }

    private var everyKeepStopped: [String] {
        [HoldAnswerKey.nothingLeaves, .nothingMoreLeaves].map { $0.text(whoKeepsWorking) }
    }

    private var everyAllowOnce: [String] {
        [
            HoldAnswerKey.uploadGoesThrough.text(),
            HoldAnswerKey.connectionGoesThrough.text(),
            HoldAnswerKey.connectionsGoThrough.text(formatter.count(HoldPrompt.mostFlows)),
        ]
    }
}
