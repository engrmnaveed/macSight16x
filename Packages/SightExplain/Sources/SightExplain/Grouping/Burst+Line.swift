// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightPolicy

public extension Burst {
    /// The class of a line: what the policy did with its connections (plan part 2).
    enum Line: Sendable, Equatable {
        /// Let through: a pass, a note, or no verdict because no filter decided. Every line of another account's
        /// connections, for which the person's policy decides nothing (`../decisions.md` #62 a).
        case flowing

        /// Held: one line for each hold, which the connections joined to that hold share while it is not closed, across
        /// a gap and however long it lasts. The line keeps its identity when the hold ends, and is worded again by its
        /// outcome. It is sealed only once nothing in it is open, so it closes when it is sealed.
        case held(Hold)

        /// Stopped, without a hold, for a reason, or for none that was given.
        case stopped(reason: ReasonCode?)
    }

    /// A hold, as its line tells it.
    struct Hold: Sendable, Equatable {
        /// Which hold.
        public let id: HoldID

        /// Whether it waits, and if not how it ended, as the latest record of it says. A line whose connections all
        /// ended before the answer keeps saying it waits, even once closed: the grouper has no input for a hold's
        /// outcome yet (M3).
        public let outcome: HoldFacts.Outcome

        /// How many bytes its connections tried to send in all, known only when known for each of them.
        public let attempted: Observed<UInt64>

        /// Whether a gap in the connection stream fell inside the line while it took connections. Connections joined
        /// to the hold during the gap may not have been seen, so its count of connections and `attempted` are then
        /// never a complete count.
        public let gapInside: Bool
    }

    /// Why and when a burst stopped taking connections.
    struct Seal: Sendable, Equatable {
        /// Why.
        public let reason: SealReason

        /// When: the moment its quiet or its span ran out, the start of the gap, or the moment a limit was reached.
        public let time: Date
    }

    /// Why a burst stopped taking connections.
    enum SealReason: Sendable, Equatable {
        /// Nothing in it was open, and the connection stream was read more than Q past its last activity with no gap
        /// between: for a held line, past its last activity or the end of a later gap inside it.
        case quiet
        /// The connection stream was read M past its first sighting; or a connection reported late, placed before the
        /// first sighting of the burst it would have joined, would have spread that burst over M or more, and has this
        /// burst of its own. Never a held line.
        case span
        /// A gap in the connection stream started, so nothing is joined across it: the burst was open when it started,
        /// or its connection was first seen before a gap that had started by the time it was reported. Never a held
        /// line, which a gap does not split.
        case gap(Observed<GapReason>)
        /// Too many bursts were open, and it was the oldest of its subject and class, or of the subject with the most
        /// open bursts (`Configuration.openBurstsPerSubjectAndClass`, `Configuration.openBursts`). Never a held line
        /// with an open connection.
        case limit
    }
}
