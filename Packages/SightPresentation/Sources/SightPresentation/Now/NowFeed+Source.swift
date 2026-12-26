// SPDX-License-Identifier: Apache-2.0

import SightExplain

public extension NowFeed {
    /// Where the day is read from, and what its words are made with.
    struct Source: Sendable {
        let agents: AgentsSource
        let activity: ActivityFeed
        let sinceLook: DaySource
        let context: SentenceContext

        /// Pairs the agents' source with the window's own Activity feed, whose words the lines are taken from, and the
        /// context of the words, whose reserved names come from the registry the source named its agents by.
        ///
        /// `sinceLook` tells the day to the lines since the person last looked, apart from Activity's own
        /// (`ActivitySinceLook`). A source that keeps where one page stands, as a stored day does, is given here as one
        /// more of its own and never as Activity's, or each of the two would be told what the other had asked for.
        public init(_ agents: AgentsSource, activity: ActivityFeed, sinceLook: DaySource, context: SentenceContext) {
            self.agents = agents
            self.activity = activity
            self.sinceLook = sinceLook
            self.context = context
        }
    }

    /// The day has new data. It may be called as often as there is, whatever the window shows (`ActorsReads`).
    func dayHasNewData() {
        reads.dayHasNewData()
    }

    /// The day began again: the person's erase of the activity is done, or it is midnight. What Now shows of the day
    /// goes at once, rows, lines and status, whether it can be seen or not, and nothing asked for before then is ever
    /// shown. In sight the day is read again. The window's Activity, whose day the lines are of, is told in the same
    /// turn. Made while an erase is still to come, the call would read again what is about to go.
    func dayBeganAgain() {
        reads.dayBeganAgain()
    }
}

extension NowFeed {
    /// Whether what a read says of who runs may change with nothing to tell of it (`ActorsPage`).
    func mayChangeSoon(_ read: NowWording.Read) -> Bool {
        read.day.goingOn.mayChangeSoon
    }

    /// Returns after a second, when the vitals are read again, or when its task is cancelled.
    nonisolated static func waitForTurn() async {
        try? await Task.sleep(for: .seconds(1))
    }
}
