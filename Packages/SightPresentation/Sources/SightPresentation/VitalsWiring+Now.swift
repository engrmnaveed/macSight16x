// SPDX-License-Identifier: Apache-2.0

import SightCore

public extension VitalsWiring {
    /// The Now section's feed for a main window being made, from this wiring's provider, claiming on `board` under a
    /// name of its own. It lists no processes, so it does not hold the per-process sampler.
    ///
    /// - Parameters:
    ///   - lastLook: When the person last looked at Now, which whoever makes the feeds keeps for the run of the app.
    ///   - isOfLooks: Whether the source only looks at connections now and then.
    ///   - refresh: What makes the day be read again while Now stays in sight.
    ///   - source: Where the day is read from, or `nil` in a build that reads no connections, as in live mode today:
    ///     Now then says so over the vitals.
    func makeNowFeed(
        board: AttentionBoard,
        lastLook: NowLastLook,
        isOfLooks: Bool,
        refresh: NowFeed.Refresh,
        source: (@MainActor () -> NowFeed.Source?)?
    ) -> NowFeed {
        makeNowFeed(
            board: board,
            lastLook: lastLook,
            isOfLooks: isOfLooks,
            refresh: refresh,
            waitForLimit: AgentsFeed.waitForReadLimit,
            source: source
        )
    }
}

extension VitalsWiring {
    /// The same, with what the wait for a read's limit is: a test passes one that no slow Mac can end.
    func makeNowFeed(
        board: AttentionBoard,
        lastLook: NowLastLook,
        isOfLooks: Bool,
        refresh: NowFeed.Refresh,
        waitForLimit: @escaping @Sendable () async -> Void = AgentsFeed.waitForReadLimit,
        source: (@MainActor () -> NowFeed.Source?)?
    ) -> NowFeed {
        let feed = NowFeed(
            provider: provider,
            now: now,
            claim: { [weak board] in board?.claim($0, for: AttentionBoard.Consumer.now) },
            lastLook: lastLook,
            isOfLooks: isOfLooks,
            refresh: refresh,
            waitForLimit: waitForLimit,
            source: source
        )
        hourHolders.add(feed)
        return feed
    }
}
