// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// What the source of connections is doing now, for a page to say beside a day. It is never part of the day: a gap that
/// is going on is stored only once a look completes, so until then this alone says that nothing is seen.
///
/// The names are those of the source that looks at intervals, which the app maps to these.
public struct ObserverState: Sendable, Hashable {
    /// What it is doing.
    public enum Activity: Sendable, Hashable, CaseIterable {
        /// It is not turned on, as before Sight has started it.
        case off
        /// Its next look is late, and the one under way has not come to an end.
        case stuck
        /// Its next look is late, and none is under way, as at the first moment after the Mac wakes.
        case behind
        /// Its latest look could not read which processes there are.
        case notObserving
        /// It is at one of its two limits: its latest look stopped at the most processes or connections it reads, or
        /// less than a minute ago more short-lived programs started between two looks than its watch on them follows.
        case behindCap
        /// It was turned on, and has not finished a look yet.
        case starting
        /// None of these: it looks when it should and reads all it is meant to.
        case observing
    }

    /// What it is doing.
    public let activity: Activity

    /// The moment of its latest look that came to an end, by the Mac's clock, or `nil` before the first. What came
    /// after it may not have been seen, so a page says since when (`Sentence.observing(_:now:context:)`). It is not
    /// the moment from which the next look was late, which comes some seconds after it.
    public let since: Date?

    /// How many of the person's processes the latest look could not use, or why that is not known.
    public let processesNotRead: Observed<UInt32>

    /// Makes a state.
    public init(_ activity: Activity, since: Date?, processesNotRead: Observed<UInt32>) {
        self.activity = activity
        self.since = since
        self.processesNotRead = processesNotRead
    }
}
