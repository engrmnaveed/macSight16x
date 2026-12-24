// SPDX-License-Identifier: Apache-2.0

import Foundation

/// What is stored of a day but its connections: when Sight was looking and how, the sessions, and the last erase. None
/// of it says where anything connected, so a reader has it even while past connections must not be read.
public struct FlowDayFrame: Sendable, Hashable {
    /// The runs that were going on in the day, oldest first.
    public let runs: [FlowRunRecord]

    /// Which of them Sight opened since it started. There is none until the pipeline has opened its first: until then
    /// the last start's run is the latest that is stored, and it has no end, since neither a crash nor an ordinary
    /// quit writes one.
    public let runsOfThisStart: Set<FlowRunID>

    /// The longest time between two looks that was in force in the day, by run. One with exact times has none, and nor
    /// has one of which no minute of the day is stored.
    public let longestIntervals: [FlowRunID: Duration]

    /// The gaps that reach into the day. Nothing was observed inside one, on its stream.
    public let gaps: [FlowGapRecord]

    /// How many runs and gaps could not be read. While it is not zero, the day is not known whole.
    public let unreadable: Int

    /// When the earliest run that is still stored began, on any day, or `nil` when there is none. Nothing is known of
    /// the time before.
    public let earliestRun: Date?

    /// The sessions that were going on in the day, the latest first.
    public let sessions: FlowSessionPage

    /// When the connection history was last erased, on any day, or `nil` when it never was.
    public let lastErased: Date?

    /// By how many seconds the Mac's clock was ahead of store time when the store last read it, less than zero where
    /// it was behind, and nothing on an ordinary day. A time that is shown to a person has it added (store.md §7). It
    /// is of the same moment as the rest: a correction changes it together with the times that are stored.
    public let clockAhead: TimeInterval

    /// Makes the frame of a day.
    public init(
        runs: [FlowRunRecord],
        runsOfThisStart: Set<FlowRunID>,
        longestIntervals: [FlowRunID: Duration],
        gaps: [FlowGapRecord],
        unreadable: Int,
        earliestRun: Date?,
        sessions: FlowSessionPage,
        lastErased: Date?,
        clockAhead: TimeInterval
    ) {
        self.runs = runs
        self.runsOfThisStart = runsOfThisStart
        self.longestIntervals = longestIntervals
        self.gaps = gaps
        self.unreadable = unreadable
        self.earliestRun = earliestRun
        self.sessions = sessions
        self.lastErased = lastErased
        self.clockAhead = clockAhead
    }
}
