// SPDX-License-Identifier: Apache-2.0

import SightExplain

public extension NowFeed {
    /// Where the day is read from, and what its words are made with.
    struct Source: Sendable {
        let agents: AgentsSource
        let activity: ActivityFeed
        let context: SentenceContext

        /// Pairs the agents' source with the window's own Activity feed, whose words the lines are taken from, and the
        /// context of the words, whose reserved names come from the registry the source named its agents by.
        public init(_ agents: AgentsSource, activity: ActivityFeed, context: SentenceContext) {
            self.agents = agents
            self.activity = activity
            self.context = context
        }
    }

    /// The day has new data. It may be called as often as there is, whatever the window shows (`ActorsReads`).
    func dayHasNewData() {
        reads.dayHasNewData()
    }
}

extension NowFeed {
    /// Returns after a second, when the vitals are read again, or when its task is cancelled.
    nonisolated static func waitForTurn() async {
        try? await Task.sleep(for: .seconds(1))
    }
}
