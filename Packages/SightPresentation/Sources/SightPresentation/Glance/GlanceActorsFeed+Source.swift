// SPDX-License-Identifier: Apache-2.0

import SightExplain
import SightUI

public extension GlanceActorsFeed {
    /// What makes the feed read again while the strip stays. There is one clock and never two.
    enum Refresh: Sendable {
        /// Its own minute, by the source's clock, where nothing says when there is new data. Demo mode has it, and a
        /// clock that stands still, so no minute passes there.
        case everyMinute
        /// `dayHasNewData()` alone. Whoever makes the feed so has to call it, also once at each opening: the first read
        /// waits for that call, a second at most (`GlanceFirstRead`).
        case whenTold
    }

    /// Where a day is read from, and what its words are made with.
    struct Source {
        let agents: AgentsSource
        let context: SentenceContext

        /// Pairs a source with the context of its words, whose reserved names come from the registry the source named
        /// its agents by.
        public init(_ agents: AgentsSource, context: SentenceContext) {
            self.agents = agents
            self.context = context
        }
    }

    /// A feed of a build that reads no connections: "Connections aren't visible yet.", and a header of the vitals
    /// alone.
    static func unavailable() -> GlanceActorsFeed {
        // It never loads and never reads, so neither the kind of day nor the clock matters.
        GlanceActorsFeed(
            isOfLooks: false,
            refresh: .whenTold,
            now: { .now },
            waitForLimit: AgentsFeed.waitForReadLimit,
            source: nil
        )
    }
}

extension GlanceActorsFeed {
    /// What stands under the strip where no connection is read.
    static var notVisible: GlanceActors {
        .unavailable(GlanceNotice.notVisibleYet.text.text)
    }
}
