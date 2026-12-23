// SPDX-License-Identifier: Apache-2.0

import SightCore

public extension VerdictWord {
    /// The word of a place's Status column (B9): what the policy did with its connections of the day.
    ///
    /// It is made by the rules of a line of the timeline, and no others: the connections that were in no hold earn the
    /// word a flowing line would, those of each hold outcome the word a held line would, and the place takes the
    /// strictest of them. So a place with one stopped connection among many reads "Stopped", and "In scope" is said
    /// only when a scope passed every one. "New" is said only of a note that is an actor's first contact, never of a
    /// place that is not kept, for which no first contact is worked out (`../decisions.md` #98).
    ///
    /// Another account's place reads "Seen only", whatever its connections' records say: it is shown for visibility
    /// alone, and the person's policy decides nothing for it (`../decisions.md` #62 a).
    init(_ entry: LedgerEntry) {
        guard entry.account == .person else {
            self = .notDecided
            return
        }
        let isNew = (entry.kept?.firstContact.noted ?? 0) > 0
        var words = entry.decisions.holds.map { hold in
            Self.held(hold.outcome, closed: hold.openConnections == 0, decisions: hold.decisions)
        }
        if entry.decisions.withoutHold.connections > 0 {
            words.append(Self.flowing(entry.decisions.withoutHold, firstContact: .known(isNew)))
        }
        self = Self.strictest(of: words)
    }

    /// Whether the word is one a person may want to look at: a note, a hold or a stop, which B9 draws in a status
    /// color, and none of the passes.
    var isWorthALook: Bool {
        switch self {
        case .new, .noted, .held, .heldAnswerNotKnown, .stopped, .stoppedByYou: true
        case .inScope, .allowed, .notAConnection, .notDecided: false
        }
    }
}

extension VerdictWord {
    /// The words from the least strict to the strictest: the order in which a flowing line's connections take one from
    /// the other, then the holds and the stops. "Stopped" comes last, since "Stopped by you" is not true of a place
    /// where something else was stopped by a scope or a rule.
    static let byStrictness: [VerdictWord] = [
        .notAConnection, .inScope, .allowed, .notDecided, .noted, .new, .heldAnswerNotKnown, .held, .stoppedByYou,
        .stopped,
    ]

    /// The strictest of some words, or "Seen only" of none.
    static func strictest(of words: [VerdictWord]) -> VerdictWord {
        byStrictness.last(where: words.contains) ?? .notDecided
    }
}
