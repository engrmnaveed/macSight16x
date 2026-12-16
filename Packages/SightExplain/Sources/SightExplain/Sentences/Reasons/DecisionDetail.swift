// SPDX-License-Identifier: Apache-2.0

import SightCore

/// The detail of a decision, for the 16× inspector's Decision section (B10) and the hold prompt's "Why it was held"
/// (C1): the verdict's line, its reason, and its signals in order, as values a view draws.
///
/// - **The verdict's line** (`verdict`): the word of the row and how it ended, "Stopped" and "by you at 09:40:31, after
///   Sight held it for 24 seconds". Where the provider could not hold or stop a connection, or is not known to have, it
///   says "Would have been held" or "Would have been stopped", never that Sight did, and `note` says why.
/// - **The reason** (`reason`): the sentence of the reason code, or `nil` where no reason is given. Nothing is made up
///   for a decision with none.
/// - **The signals** (`signals`), strongest first: what adds, each with its strength as a word (Strong, Medium,
///   Light), never a number; then the context ("An agent made it"), and what lowers the score, which are no reasons
///   and carry no strength. Within one strength they keep the order the evaluator gave them, apart from more points
///   first.
/// - **The strongest line** (`strongestWhy`): where one line fits (A4), the strongest signal that adds, with a final
///   stop. `strongest(_:)` is the first few that add, for a prompt with room for three.
///
/// A view draws each sentence's name spans in the style no name can imitate (`docs/engineering/views.md` §12.3);
/// only the enclosing agent's name, in the reason of a stricter outer session, is one, so a detail has at most one.
/// Every sentence in it prints as a placeholder (`Sentence`), so printing a detail shows no name.
public struct DecisionDetail: Sendable, Hashable {
    /// The verdict as B10 has it: a word, and how it came about.
    public struct VerdictLine: Sendable, Hashable {
        /// The word: "Held", "Stopped", "Allowed", "Noted", or "Would have been held" or "Would have been stopped".
        public let word: Sentence

        /// How it came about, in lower case to follow the word ("by you at 09:40:31, after Sight held it for 24
        /// seconds", "waiting for you"), or `nil` when nothing more is known or said.
        public let how: Sentence?

        /// What stands between the word and its continuation: a comma after "Held", a space otherwise.
        let separator: String

        /// The whole line in the plain reading: "Stopped by you at 09:40:31, after Sight held it for 24 seconds".
        public var text: String {
            guard let how else { return word.text }
            return word.text + separator + how.text
        }
    }

    /// One signal in the list, with its words and how strong it is.
    public struct SignalLine: Sendable, Hashable {
        /// The signal's words, a short line with no final stop.
        public let sentence: Sentence

        /// What it does among the others: it adds, it gives context, or it lowers the score.
        public let role: DecisionSignal.Role

        /// How strong it is, for a signal that adds; `nil` for context and for what lowers the score.
        public let strength: DecisionSignal.Strength?

        /// The strength as its word, "Strong", "Medium" or "Light", or `nil` where there is none.
        public var strengthWord: String? {
            strength?.word
        }
    }

    /// The verdict's line.
    public let verdict: VerdictLine

    /// Why, or `nil` when no reason is given.
    public let reason: Sentence?

    /// The signals in order: those that add, strongest first, then context, then what lowers the score.
    public let signals: [SignalLine]

    /// What to say beside the verdict where no filter carried it out, or `nil`.
    public let note: Sentence?

    /// The strongest signal that adds, with a final stop, for where only one line fits (A4), or `nil` when none adds.
    public let strongestWhy: Sentence?

    /// The detail of a decision, with its words made now with `context`.
    public init(_ facts: DecisionFacts, context: SentenceContext) {
        let line = Self.verdictLine(facts, formatter: context.formatter)
        verdict = line.verdict
        note = line.note
        reason = facts.reason.map { reason in
            Sentence.reason(reason, verdict: facts.verdict, outer: facts.outer, context: context)
        }
        let ordered = Self.ordered(facts.signals)
        signals = ordered.map { signal in
            SignalLine(
                sentence: Sentence.signal(signal, actor: facts.actor, context: context),
                role: signal.role,
                strength: signal.strength
            )
        }
        strongestWhy = ordered.first(where: { $0.role == .adds }).map { signal in
            Sentence(body: signalBody(signal.fact, actor: facts.actor, formatter: context.formatter) + ".")
        }
    }

    /// The first `count` signals that add, strongest first: what a prompt with room for a few shows.
    public func strongest(_ count: Int) -> [SignalLine] {
        Array(signals.filter { $0.role == .adds }.prefix(max(count, 0)))
    }

    /// The signals in the order the detail states: those that add by points, the most first, and those with equal
    /// points in the order given; then context; then what lowers the score, in the order given.
    private static func ordered(_ signals: [DecisionSignal]) -> [DecisionSignal] {
        func rank(_ role: DecisionSignal.Role) -> Int {
            switch role {
            case .adds: 0
            case .context: 1
            case .lowers: 2
            }
        }
        return signals.enumerated().sorted { left, right in
            let (one, other) = (left.element, right.element)
            if rank(one.role) != rank(other.role) {
                return rank(one.role) < rank(other.role)
            }
            if one.role == .adds, one.points != other.points {
                return one.points > other.points
            }
            return left.offset < right.offset
        }.map(\.element)
    }
}
