// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightSampling

/// What the provider's status says of its fork watch at one moment.
struct WatchReading: Sendable, Equatable {
    /// The moment, in stream time, as the span below is.
    let moment: Date
    /// What the watch has done since the provider started.
    let counts: ForkWatchCounts
    /// The latest span in which it was at its limit, or `nil` when it never was.
    let limited: ObservationGap?
}

extension WatchReading {
    /// Takes them out of a status.
    init(_ status: SamplingStatus) {
        self.init(moment: status.moment, counts: status.forkWatch, limited: status.watchLimited)
    }
}

/// What the fork watch did in one run of `LabPace`, and how much it saw.
struct PaceFigures: Sendable, Equatable {
    /// A span, counted from the run's beginning.
    struct Span: Sendable, Equatable {
        let from: Duration
        let to: Duration
    }

    /// The latest span in which the watch was at its limit, or `nil` when it never was in the run. The status keeps the
    /// latest one for good, so asking at the end of a run is enough to know whether there was any.
    let limited: Span?

    /// Polls that the budget left out.
    let pollsPutOff: UInt64
    /// How often notices waited for the budget.
    let noticesHeldBack: UInt64
    /// New programs that the watch found and did not read.
    let childrenLeftToLooks: UInt64
    /// What its rounds spent, in the budget's own unit: what they read, and what each round costs besides.
    let spent: UInt64

    /// How many commands made their connection.
    let made: Int
    /// How many of those connections were reported.
    let seen: Int

    /// Makes them of what the status said before and after. `perRound` is what the budget counts for a round.
    init(from before: WatchReading, to after: WatchReading, perRound: Int, made: Int, seen: Int) {
        limited = after.limited.flatMap { span in
            // One that ended before the run is no part of it.
            guard span.to >= before.moment else { return nil }
            return Span(
                from: .seconds(max(0, span.from.timeIntervalSince(before.moment))),
                to: .seconds(span.to.timeIntervalSince(before.moment))
            )
        }
        pollsPutOff = after.counts.pollsPutOff - before.counts.pollsPutOff
        noticesHeldBack = after.counts.noticesHeldBack - before.counts.noticesHeldBack
        childrenLeftToLooks = after.counts.childrenLeftToPass - before.counts.childrenLeftToPass
        spent = after.counts.reads - before.counts.reads
            + (after.counts.rounds - before.counts.rounds) * UInt64(max(0, perRound))
        self.made = made
        self.seen = seen
    }

    /// What one command cost, or `nil` where none made its connection.
    var spentPerCommand: Double? {
        made > 0 ? Double(spent) / Double(made) : nil
    }
}
