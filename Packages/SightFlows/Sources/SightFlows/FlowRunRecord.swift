// SPDX-License-Identifier: Apache-2.0

import Foundation

/// What a reader gets for one stored run: the run as it was opened, and how far the store has it.
public struct FlowRunRecord: Sendable, Hashable {
    /// The run as it was opened.
    public let run: FlowRun

    /// How far the store has it, with its identifier.
    public let progress: FlowRunProgress

    /// Makes a record, or refuses a time before the run started or one that is not a number.
    public init(
        id: FlowRunID,
        run: FlowRun,
        readThrough: Date,
        latestLook: Date?,
        ended: Date?
    ) throws(FlowValueRefusal) {
        self.run = run
        progress = try FlowRunProgress(
            run: id,
            of: run,
            readThrough: readThrough,
            latestLook: latestLook,
            ended: ended
        )
    }

    /// The run's identifier.
    public var id: FlowRunID {
        progress.run
    }

    /// When a connection of this run was last seen open, as far as the store has read it: for one still open that the
    /// provider's looks still see, the later of its stored last sighting and the latest look, that look capped at what
    /// was read; for any other, its stored last sighting. Nothing is written for a connection only seen again
    /// (`../decisions.md` #52 a), so a reader takes it from here.
    public func lastSeen(of facts: FlowFacts) -> Date {
        guard facts.end == nil, facts.sighted == true, let look = progress.latestLook else { return facts.lastSeen }
        return max(facts.lastSeen, min(look, progress.readThrough))
    }
}
