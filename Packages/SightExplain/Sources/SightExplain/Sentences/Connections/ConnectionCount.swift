// SPDX-License-Identifier: Apache-2.0

import SightCore

/// How many connections a line had, as far as it is known: one, a count, at least a count, or not known beyond there
/// being one.
struct ConnectionCount: Equatable {
    /// How much is known of the count.
    enum Kind: Equatable {
        /// Exactly one.
        case one
        /// Exactly `number`, more than one.
        case many
        /// At least `number`, more than one: a gap fell inside the hold, so connections joined to it may not have been
        /// seen (the lead's ruling W2 c on M2-10's grouping).
        case atLeast
        /// At least one, and no more is known: the grouper could not follow every connection, so its count may hold one
        /// twice (`Burst.untracked`); or every connection moved away; or one was seen with a gap inside the hold.
        case some
    }

    let kind: Kind

    /// The connections the burst counts.
    let number: Int

    /// `number` as the formatter shows it.
    let shown: String

    /// The count of a burst's connections.
    init(_ burst: Burst, formatter: SightFormatter) {
        number = burst.connections
        shown = formatter.count(number)
        var gapInside = false
        if case let .held(hold) = burst.line {
            gapInside = hold.gapInside
        }
        kind = if number == 1, !gapInside {
            .one
        } else if number < 2 || burst.untracked > 0 {
            .some
        } else if gapInside {
            .atLeast
        } else {
            .many
        }
    }

    /// The number a plural form is chosen by (`Plural`): 1 for one connection or one not known beyond being one, so a
    /// sentence about it says "it"; the count for more, so it says "them".
    var pluralNumber: Int {
        switch kind {
        case .one, .some: 1
        case .many, .atLeast: number
        }
    }

    /// The count after "had" or "made": "a connection", "3 connections", "at least 3 connections".
    var phrase: String {
        switch kind {
        case .one, .some: CountPhrase.aConnection.text()
        case .many: CountPhrase.connections.text(shown)
        case .atLeast: CountPhrase.atLeastConnections.text(shown)
        }
    }

    /// What Sight held: "the connection" (B10), "a connection" when no more is known, or the count.
    var heldObject: String {
        kind == .one ? CountPhrase.theConnection.text() : phrase
    }
}
