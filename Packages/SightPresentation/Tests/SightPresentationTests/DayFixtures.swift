// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightDemo
@testable import SightExplain
import SightNet
@testable import SightPresentation

extension DayCoverage {
    /// What a source can know that is told of every connection and decides on none, and of a host's name knows this
    /// much, or with none given what no source at all can know.
    static func names(_ names: Coverage?) -> DayCoverage {
        guard let names else { return DayCoverage([]) }
        var source = ProviderCapabilities.sampling
        source.scope = .allProcesses
        source.coverage.existence = .exact
        source.coverage.hostName = names
        return DayCoverage([source])
    }

    /// What live mode's sampler can know, which looks at intervals and at the person's own processes alone.
    static let looks = DayCoverage([.sampling])
}

extension DaySource {
    /// A source that gives a page these inputs, and of the day besides only what its sources can know.
    static func giving(
        coverage: DayCoverage = .names(.exact),
        _ inputs: @escaping @Sendable (LedgerPosition?, Date) async -> LedgerInputs
    ) -> DaySource {
        telling(coverage: coverage) { position, moment in
            await DayTelling(inputs: inputs(position, moment), begun: [], coverage: coverage)
        }
    }

    /// A source that tells a page the day this way.
    static func telling(
        coverage: DayCoverage = .names(.exact),
        _ tell: @escaping @Sendable (LedgerPosition?, Date) async throws -> DayTelling
    ) -> DaySource {
        DaySource(
            browsers: .sampleDay,
            coverage: coverage,
            tell: tell,
            state: { ObserverState(.observing, since: nil, processesNotRead: .known(0)) }
        )
    }

    /// The day that a list of changes makes, each told once: `changes` gives those there were by a moment, an earlier
    /// moment's first, and among them how far they were read, of which the last word counts. A moment with fewer than
    /// were told, as when a clock is set back, begins the book again.
    static func changes(
        coverage: DayCoverage = .names(.exact),
        begun: @escaping @Sendable (Date) -> [SessionStart] = { _ in [] },
        _ changes: @escaping @Sendable (Date) -> [BurstGrouper.Input]
    ) -> DaySource {
        telling(coverage: coverage) { position, moment in
            var told: [BurstGrouper.Input] = []
            var read: BurstGrouper.Input?
            for change in changes(moment) {
                if case .watermark = change {
                    read = change
                } else {
                    told.append(change)
                }
            }
            let mark = UInt64(told.count)
            let from = position.flatMap { $0.mark <= mark ? $0 : nil }
            let new = Array(told.dropFirst(Int(from?.mark ?? 0))) + (read.map { [$0] } ?? [])
            return DayTelling(
                inputs: LedgerInputs(of: NetworkDay.book(), after: from, mark: mark, inputs: new, coverage),
                begun: begun(moment),
                coverage: coverage
            )
        }
    }

    /// The sample day's connections as its observer saw them and, where `hasStarts`, the sessions that started in it.
    static func sampleDay(_ activity: DemoActivity, hasStarts: Bool = true) -> DaySource {
        changes(
            coverage: DayCoverage([activity.observer.capabilities]),
            begun: { hasStarts ? activity.sessionStarts(through: $0) : [] },
            { activity.inputs(through: $0) }
        )
    }
}

extension ActivityFeed {
    /// A feed of a source as the tests make one. The limit of a read never passes unless a test gives `limit` and lets
    /// it through, so that no test depends on how long a read takes.
    static func of(
        _ source: DaySource,
        sensitiveReads: (@Sendable (Date) -> [SensitiveRead])? = nil,
        context: SentenceContext = ActivityFeedTests.context,
        refresh: DayRefresh = .everyMinute,
        connectivity: ActivityConnectivity? = nil,
        limit: Gate? = nil,
        now: @escaping @Sendable () -> Date
    ) -> ActivityFeed {
        ActivityFeed(
            source: source,
            sensitiveReads: sensitiveReads,
            context: context,
            refresh: refresh,
            connectivity: connectivity,
            now: now,
            waitForLimit: {
                if let limit {
                    await limit.pass()
                } else {
                    await AgentsDay.untilCancelled()
                }
            }
        )
    }
}
