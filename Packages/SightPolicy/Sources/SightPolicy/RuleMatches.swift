// SPDX-License-Identifier: Apache-2.0

import SightCore

/// What the rules of one kind of subject say of a flow: the first that decides and, before it, the first that is only
/// a floor of a Note and of a Hold.
///
/// That is all such rules can say. Only a Note or a Hold can be a floor (`MatchUse`), one floor takes another's place
/// only if it is stricter (`FloorRule`), a grant answers every Hold alike, and no rule after the one that decides is
/// reached. So however many rules match, no more than three of them bear on the answer.
struct RuleMatches {
    /// A rule that matches.
    struct Match {
        /// Its place among the table's rules, which is the order they are applied in.
        let rule: UInt32

        /// Whether the match rests only on what is known and tied to the address.
        let isConfirmed: Bool
    }

    /// The first rule that decides.
    private(set) var deciding: Match?

    private var firstNote: Match?
    private var firstHold: Match?

    /// The first rule that is only a floor of a Note, if it is reached.
    var noteFloor: Match? {
        firstNote.flatMap { isReached($0.rule) ? $0 : nil }
    }

    /// The first rule that is only a floor of a Hold, if it is reached.
    var holdFloor: Match? {
        firstHold.flatMap { isReached($0.rule) ? $0 : nil }
    }

    /// Whether a rule comes before the first that decides, as far as is known by now. One that does not need not be
    /// matched.
    func isReached(_ rule: UInt32) -> Bool {
        deciding.map { rule < $0.rule } ?? true
    }

    /// Takes a match. They may come in any order.
    mutating func take(_ match: Match, _ verdict: Verdict, as use: MatchUse) {
        guard isReached(match.rule) else { return }
        switch (use, verdict) {
        case (.decides, _): deciding = match
        case (.floor, .hold): firstHold = Self.first(firstHold, match)
        case (.floor, _): firstNote = Self.first(firstNote, match)
        }
    }

    private static func first(_ one: Match?, _ other: Match) -> Match {
        guard let one, one.rule < other.rule else { return other }
        return one
    }
}
