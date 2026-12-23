// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

public extension ObservationGap {
    /// The part of a day before Sight first ran on this Mac, as a time when it was not running, or `nil` when there is
    /// none: Sight first ran before the day began, or as it did.
    ///
    /// A store adds the time between two runs of Sight, and before the first there was none to begin it. So whoever
    /// gives a day's inputs adds this one, or that day would read as if Sight had watched from midnight.
    ///
    /// It is `nil` too when the person has ever erased the activity. The first run still known is then only the first
    /// since, and what was before it is the person's own to erase: the day begins at the erase instead
    /// (`CoveredTime.dayStart(midnight:erased:)`), and Sight is never said not to have been running then.
    static func beforeFirstRun(dayStart: Date, firstRun: Date, erased: Date?) -> ObservationGap? {
        guard erased == nil, firstRun > dayStart else { return nil }
        return ObservationGap(from: dayStart, to: firstRun, reason: .notRunning)
    }
}
