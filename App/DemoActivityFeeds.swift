// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightDemo
import SightExplain
import SightPresentation
import SightVitals

/// Makes demo mode's Activity feeds from the sample day (docs/engineering/views.md §13.5), which it shares with the
/// other sections that read it (`DemoDay`). The day is read with the first feed, not at launch.
@MainActor
final class DemoActivityFeeds {
    private let day: DemoDay
    private let connectivity: ActivityConnectivity

    /// Makes the maker for a sample day, with the vitals provider whose network path says whether the Mac is offline.
    /// It reads nothing until the first feed.
    init(day: DemoDay, vitals: any VitalsProvider) {
        self.day = day
        connectivity = .vitals(vitals)
    }

    /// A feed for a window being made, on the demo clock: the sample day's connections and the sessions that started in
    /// it, from the source Network has (`DemoDayTelling`), and the reads of a secret thing, each a line at 1× and a row
    /// of the 4× table, where a detail strip also names a session's project. With no activity (`DemoDay`), Activity has
    /// no source.
    func makeFeed() -> ActivityFeed {
        let (clock, scenario, activity) = (day.session.clock, day.session.scenario, day.reading.activity)
        return ActivityFeed(
            source: activity.map { DemoDayTelling(scenario: scenario, activity: $0).source },
            sensitiveReads: activity.map(Self.sensitiveReads(of:)),
            context: day.reading.sentences,
            refresh: .everyMinute,
            connectivity: connectivity,
            now: { clock.now }
        )
    }

    private static func sensitiveReads(of activity: DemoActivity) -> @Sendable (Date) -> [SensitiveRead] {
        { activity.sensitiveReads(through: $0) }
    }
}
