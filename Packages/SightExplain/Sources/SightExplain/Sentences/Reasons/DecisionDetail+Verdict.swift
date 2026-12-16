// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

extension DecisionDetail {
    /// The verdict's line and the note under it, from the decision.
    ///
    /// - A hold that was answered ran in a filter that could hold, so its words are said whatever else is not known.
    /// - Without one, "Held" and "Stopped" are said only where the provider could hold or stop: `canEnforce` known
    ///   to be true. Where it is known to be false, or is not known, the words say what policy would have done
    ///   ("Would have been held") and the note says why, in words that claim no act: nothing was held or stopped, or
    ///   Sight does not know whether it could. A pass or a note is the policy's answer and needs no note.
    /// - A time or a length that is not known, or that no formatter can write, is left out, never written as zero.
    ///   A length under a second is left out as not known is (copy guide §7: no length of time is "0 seconds"). A
    ///   hold that waits has not ended: no time or length is said of it.
    static func verdictLine(
        _ facts: DecisionFacts,
        formatter: SightFormatter
    ) -> (verdict: VerdictLine, note: Sentence?) {
        if let answer = facts.hold {
            return (answered(answer, formatter: formatter), nil)
        }
        let enforced = facts.canEnforce == .known(true)
        let word = switch facts.verdict {
        case .pass:
            RowKey.allowed.text()
        case .note:
            RowKey.noted.text()
        case .hold:
            if enforced {
                RowKey.held.text()
            } else {
                DecisionKey.wouldHaveBeenHeld.text()
            }
        case .stop:
            if enforced {
                RowKey.stopped.text()
            } else {
                DecisionKey.wouldHaveBeenStopped.text()
            }
        }
        var note: Sentence?
        if !enforced, facts.verdict == .hold || facts.verdict == .stop {
            note = switch facts.canEnforce {
            case .known: Sentence(body: DecisionKey.couldOnlyWatch.text())
            case .unknown: Sentence(body: DecisionKey.enforcementNotKnown.text())
            }
        }
        return (VerdictLine(word: Sentence(body: word), how: nil, separator: " "), note)
    }

    /// The word of a hold's row and the words that follow it, by how the hold stands or ended.
    private static func words(of outcome: HoldFacts.Outcome) -> (word: RowKey, lead: DecisionKey) {
        switch outcome {
        case .waiting: (.held, .waitingForYou)
        case .keptStoppedByYou: (.stopped, .byYou)
        case .stoppedAtTimeout: (.stopped, .withNoAnswer)
        case .allowedOnce: (.allowed, .onceByYou)
        case .allowedForSession: (.allowed, .forThatSessionByYou)
        case .addedToScope: (.allowed, .becauseAddedToScope)
        }
    }

    /// The line of a hold with its answer.
    private static func answered(_ answer: HoldAnswer, formatter: SightFormatter) -> VerdictLine {
        let (word, lead) = Self.words(of: answer.outcome)
        let verdictWord = Sentence(body: word.text())
        guard answer.outcome != .waiting else {
            return VerdictLine(word: verdictWord, how: Sentence(body: lead.text()), separator: ", ")
        }
        let how = lead.text()
        let time = Self.time(answer.endedAt, formatter: formatter)
        let length = Self.length(answer.heldFor, formatter: formatter)
        let words = switch (time, length) {
        case let (time?, length?): DecisionKey.endedAtAfter.text(how, time, length)
        // "X at 09:40:31" is `WhenPhrase`'s pattern for a thing at a clock time, with the way the hold ended for X.
        case let (time?, nil): WhenPhrase.dayAtTime.text(how, time)
        case let (nil, length?): DecisionKey.endedAfter.text(how, length)
        case (nil, nil): how
        }
        return VerdictLine(word: verdictWord, how: Sentence(body: words), separator: " ")
    }

    /// The clock time, with its seconds, or `nil` when it is not known or no formatter can write it.
    private static func time(_ time: Observed<Date>, formatter: SightFormatter) -> String? {
        guard case let .known(date) = time else { return nil }
        let text = formatter.clockTimeWithSeconds(date)
        return text == SightFormatter.placeholder ? nil : text
    }

    /// The length of a hold, or `nil` when it is not known, under a second, or no formatter can write it.
    private static func length(_ length: Observed<Duration>, formatter: SightFormatter) -> String? {
        guard case let .known(duration) = length, duration >= .seconds(1) else { return nil }
        let text = formatter.duration(duration)
        return text == SightFormatter.placeholder ? nil : text
    }
}
