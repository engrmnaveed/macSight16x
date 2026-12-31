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

/// Schedule the commands a second after taking the counters, leaving time to queue the first batch.
struct PaceWork {
    let before: WatchReading
    let start: Date
    let end: Date

    init(after before: WatchReading, seconds: Int) {
        self.before = before
        start = before.moment.addingTimeInterval(1)
        end = start.addingTimeInterval(Double(seconds))
    }
}

/// What the fork watch did in one run of `LabPace`, and how much it saw.
struct PaceFigures: Sendable, Equatable {
    /// A span, counted from the run's beginning.
    struct Span: Sendable, Equatable {
        let from: Duration
        let to: Duration
    }

    /// A watch span that began during the work. A later one can replace it while the last looks run.
    let limited: Span?

    /// Both counters advanced before the wait for the last looks.
    let readDuringWork: Bool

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

    /// The last reading includes what the watch spent finishing the commands. Only a sign that started in the
    /// planned interval counts, however late the lab woke to take a reading.
    init(
        work: PaceWork,
        workEnd: WatchReading,
        to after: WatchReading,
        perRound: Int,
        made: Int,
        seen: Int
    ) {
        let before = work.before
        func sign(in reading: WatchReading) -> Span? {
            guard let span = reading.limited, span.reason == .watchLimited,
                  span.from >= work.start, span.from < work.end, span.to <= reading.moment
            else { return nil }
            return Span(
                from: .seconds(span.from.timeIntervalSince(work.start)),
                to: .seconds(span.to.timeIntervalSince(work.start))
            )
        }
        limited = sign(in: after) ?? sign(in: workEnd)
        readDuringWork = workEnd.counts.reads > before.counts.reads && workEnd.counts.rounds > before.counts.rounds
            && workEnd.moment > before.moment && after.moment >= workEnd.moment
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
