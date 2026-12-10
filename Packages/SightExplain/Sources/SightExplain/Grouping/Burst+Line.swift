// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightPolicy

public extension Burst {
    /// The class of a line: what the policy did with its connections (plan part 2).
    enum Line: Sendable, Equatable {
        /// Let through: a pass, a note, or no verdict because no filter decided.
        case flowing

        /// Held: one line for each hold, which the connections joined to that hold share. The line keeps its identity
        /// when the hold ends, and is worded again by its outcome.
        case held(Hold)

        /// Stopped, without a hold, for a reason, or for none that was given.
        case stopped(reason: ReasonCode?)
    }

    /// A hold, as its line tells it.
    struct Hold: Sendable, Equatable {
        /// Which hold.
        public let id: HoldID

        /// Whether it waits, and if not how it ended, as the latest record of it says.
        public let outcome: HoldFacts.Outcome

        /// How many bytes its connections tried to send in all, known only when known for each of them.
        public let attempted: Observed<UInt64>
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
        /// Nothing in it was open, and the connection stream was read Q past its last activity with no gap between.
        case quiet
        /// The connection stream was read M past its first sighting.
        case span
        /// A gap in the connection stream started, so nothing is joined across it: the burst was open when it started,
        /// or its connection was first seen before a gap that had started by the time it was reported.
        case gap(GapReason)
        /// Too many bursts were open, and it was the oldest (`Configuration.openBurstsPerSubjectAndClass`,
        /// `Configuration.openBursts`).
        case limit
    }
}
