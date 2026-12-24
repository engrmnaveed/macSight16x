// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightFlows

/// A book of a stored day: what the pages know it by, in the time of the Mac's clock, and where it begins in the store.
struct DayBook: Equatable {
    let ledger: LedgerBook

    /// The person's midnight.
    let midnight: Date

    let clock: DayClock

    /// Makes one by what the store says of the day. It goes on by the clock of an earlier one where that has not
    /// changed, so that the same day makes the same book.
    init(midnight: Date, _ frame: FlowDayFrame, edition: UInt64, by known: DayClock?) {
        clock = DayClock(frame.clockAhead, keeping: known)
        self.midnight = midnight
        ledger = LedgerBook(midnight: midnight, erased: frame.lastErased.map(clock.shown), edition: edition)
    }

    /// When the day began, in store time.
    var start: Date {
        clock.stored(ledger.start)
    }

    /// Whether another book is of the same day, told by the same clock, whichever was begun first.
    func isSameDay(as other: DayBook) -> Bool {
        clock == other.clock && ledger.start == other.ledger.start
            && ledger.beganAtErase == other.ledger.beganAtErase
    }
}
