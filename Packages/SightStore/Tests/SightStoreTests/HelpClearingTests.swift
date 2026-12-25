// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightExplain
@testable import SightStore
import Testing

/// The help page's figures for when old things go (M6-04) are the ones the store goes by (store.md §15.11). They are
/// written there again, since the words are in a package that doesn't know the store.
struct HelpClearingTests {
    @Test func `the figures of the help page are the store's`() {
        #expect(HelpClearing.quietStart == .seconds(ClockGuard.followWindow))
        #expect(HelpClearing.longestPause == .seconds(FlowRunTimes.longestPause))
        // The time until the runs after the pause vouch for the clock, and that of a connection, less what a day's work
        // always goes on. The longest pause comes on top.
        #expect(HelpClearing.longestStay
            == .seconds(FlowRunTimes.proof - FlowRetention.furthestMove) + KeptRecord.connections.time)
    }

    /// After a long time off, 30 days of connections go at 2 days' worth for each day Sight runs.
    @Test func `what is left after a long time off is gone after about as many weeks as the page says`() {
        let days = KeptRecord.connections.time / .seconds(FlowRetention.furthestMove)
        #expect((days / 7).rounded() == Double(HelpClearing.weeksAfterALongTimeOff))
    }
}
