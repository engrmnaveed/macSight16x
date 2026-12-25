// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain

/// A day of which nothing can be said now, with what Activity's page says in its place.
struct DayNotTold: Error {
    let notice: LedgerNotice
}

extension DayKeeping {
    /// Has the day told as it stands at a moment, or says why it cannot be, for a page that has one limit for the
    /// whole of its read and not one for each part of the day (`ActorsReads`).
    func stand(at moment: Date, _ formatter: SightFormatter) async throws(DayNotTold) -> DayStanding {
        guard let standing = await catchUp(at: moment, moved: {}) else { throw DayNotTold(notice: .notRead) }
        if let closed = standing.closed {
            throw DayNotTold(notice: LedgerNotice(closed, formatter: formatter))
        }
        return standing
    }
}
