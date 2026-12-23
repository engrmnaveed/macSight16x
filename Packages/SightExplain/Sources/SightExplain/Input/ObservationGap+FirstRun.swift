// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

public extension ObservationGap {
    /// How soon after an erase a run of Sight counts as the one the erase itself began: a minute.
    ///
    /// An erase ends the run it finds, empties the store, rebuilds its files and only then begins another. Sight was
    /// running in between, and "wasn't running" would be false of it. That takes seconds, a year's history included,
    /// and a minute is well past it. It is also the least a line about a gap can say, whose times are to the minute.
    ///
    /// Where the store is busy and it takes longer, the time between is a gap. That errs on the safe side: nothing was
    /// taken in then, so connections made in it may not be counted, as the day then says.
    static let runAfterErase: TimeInterval = 60

    /// The part of a day before the first run of Sight still known, as a time when it was not running, or `nil` when
    /// there is none. The totals of that day begin at its midnight, or at the erase if that was later
    /// (`CoveredTime.dayStart(midnight:erased:)`), and so does this.
    ///
    /// A store adds the time between two runs of Sight, and before the first there was none to begin it. So whoever
    /// gives a day's inputs adds this one, or that day would read as if Sight had watched from midnight.
    ///
    /// - Parameters:
    ///   - midnight: When the day began.
    ///   - firstRun: When the earliest run still known began. After an erase that is the first run since.
    ///   - erased: When the person last erased the activity, on any day, or `nil` for never. What was before it is
    ///     theirs to erase, and Sight is never said not to have been running then. Where no run followed it at once,
    ///     because Sight quit before the erase was over, the time from the erase to the next run is a gap like any
    ///     other. There is none where a run was going on at the erase, or began within `runAfterErase` of it.
    static func beforeFirstRun(midnight: Date, firstRun: Date, erased: Date?) -> ObservationGap? {
        if let erased, firstRun.timeIntervalSince(erased) <= runAfterErase {
            return nil
        }
        let start = CoveredTime.dayStart(midnight: midnight, erased: erased)
        guard firstRun > start else { return nil }
        return ObservationGap(from: start, to: firstRun, reason: .notRunning)
    }
}
