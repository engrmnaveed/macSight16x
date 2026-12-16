// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// The lines of the activity timeline at one moment, newest first, and the depth they were worded at.
public struct ActivityTimeline: Sendable, Hashable {
    /// The lines, newest first.
    public let lines: [ActivityLine]

    /// The moment the lines were read at, which each line's time is shown against ("4 min ago").
    public let now: Date

    /// The depth the lines were worded at. The timeline is drawn at 1× only (M2-11's second piece).
    public let depth: Depth

    /// Makes a timeline.
    public init(lines: [ActivityLine], now: Date, depth: Depth) {
        self.lines = lines
        self.now = now
        self.depth = depth
    }
}

/// What the Activity section shows.
public enum ActivityPage: Sendable, Hashable {
    /// Sight has no source of connections in this build (live mode before M2-07): F2's Unavailable state, in words
    /// that offer nothing to turn on (the lead's ruling D8 on M2-11).
    case unavailable

    /// The timeline's lines.
    case timeline(ActivityTimeline)
}
