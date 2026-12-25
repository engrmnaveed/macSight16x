// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightDemo
import SightExplain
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
            coverage: coverage,
            tell: tell,
            state: { ObserverState(.observing, since: nil, processesNotRead: .known(0)) }
        )
    }

    /// The day that a list of changes makes, each told once: `changes` gives those there were by a moment, an earlier
    /// moment's first, and then how far they were read. A moment with fewer than were told, as when a clock is set
    /// back, begins the book again.
    static func changes(
        begun: @escaping @Sendable (Date) -> [SessionStart] = { _ in [] },
        _ changes: @escaping @Sendable (Date) -> [BurstGrouper.Input]
    ) -> DaySource {
        telling { position, moment in
            let all = changes(moment)
            let mark = UInt64(all.count {
                guard case .watermark = $0 else { return true }
                return false
            })
            let from = position.flatMap { $0.mark <= mark ? $0 : nil }
            return DayTelling(
                inputs: .onward(from, mark: mark, Array(all.dropFirst(Int(from?.mark ?? 0)))),
                begun: begun(moment),
                coverage: .names(.exact)
            )
        }
    }

    /// The sample day's connections and, where `hasStarts`, the sessions that started in it.
    static func sampleDay(_ activity: DemoActivity, hasStarts: Bool = true) -> DaySource {
        changes(
            begun: { hasStarts ? activity.sessionStarts(through: $0) : [] }, { activity.inputs(through: $0) }
        )
    }
}
