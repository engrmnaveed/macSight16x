// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightExplain

extension ActivityFeed {
    /// Activity's newest lines of today at a moment, for the Now page, or `nil` with no source: worded where this
    /// page's own are, so that a day is grouped and worded once for both and neither says what the other does not.
    /// The source tells the day to the lines since the look.
    ///
    /// It is the one place where the Now page asks for them, and it changes nothing else of what Activity shows.
    func newestLines(
        through moment: Date, lastLook: Date?, since source: DaySource, budget: LookBudget? = nil,
        browserDay: Int? = nil, clock: LookBudget.Clock = .init()
    ) async -> NowActivity? {
        guard let browsers, !Task.isCancelled else { return nil }
        let edition = browsers.edition
        if let browserDay, edition.day != browserDay {
            return nil
        }
        // Both pages can restart together. Let Activity finish with their shared cursor first.
        if isShown {
            await settle()
        }
        guard edition.isCurrent, !Task.isCancelled else { return nil }
        let reply = await wording?.forNow(
            through: moment, lastLook: lastLook, since: source, of: day, budget: budget, clock: clock
        )
        return edition.isCurrent ? reply : nil
    }

    /// The Now page went out of sight: what was kept for its lines alone is let go of.
    func letGoOfNewestLines(for budget: LookBudget? = nil) async {
        await wording?.letGoOfNewer(for: budget)
    }
}
