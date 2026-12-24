// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightFlows

/// When Sight was looking, over a span of time: what a reader needs to tell a quiet time from one not observed.
public struct FlowObservation: Sendable, Hashable {
    /// The runs that were going on, oldest first.
    public let runs: [FlowRunRecord]

    /// The gaps that reach into the span. Nothing was observed inside one, on its stream, whether or not its reason is
    /// known.
    public let gaps: [FlowGapRecord]

    /// Each minute of each run, by run and then by minute. A minute with none was not observed.
    public let coverage: [CoverageReading]

    /// How many runs, gaps and minutes could not be read. While it is not zero, the span is not known whole.
    public let unreadable: Int

    /// How many stored runs and gaps were read though they hold a code this version does not know, as when a later
    /// version wrote them. Each is in `runs` or `gaps`, with no more said of it than is known.
    public let unrecognized: Int

    /// Whether everything seen before a time of the span is stored: each run that was looking then has ended, or was
    /// read up to that time. Until then a minute may still count too few. Only a resync adds to an earlier minute, and
    /// only inside its own gap.
    ///
    /// It is also true where no run was looking, as between a provider's start and its run reaching the store. Ask
    /// `runs` first whether there was one.
    public func isComplete(until time: Date) -> Bool {
        unreadable == 0 && runs.allSatisfy { $0.progress.ended != nil || $0.progress.readThrough >= time }
    }
}
