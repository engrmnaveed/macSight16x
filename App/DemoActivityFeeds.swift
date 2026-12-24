// SPDX-License-Identifier: Apache-2.0

import SightDemo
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

    /// A feed for a window being made, on the demo clock.
    func makeFeed() -> ActivityFeed {
        let clock = day.session.clock
        return ActivityFeed(
            source: day.reading.activity.map(Self.source(of:)),
            context: day.reading.sentences,
            connectivity: connectivity,
            now: { clock.now }
        )
    }

    /// The sample day's activity as the timeline's source: its connections, the sessions that started in it and the
    /// reads of a secret thing, each a line at 1× and a row of the 4× table, where a detail strip also names a
    /// session's project. With no activity (`DemoDay`), Activity has no source.
    private static func source(of activity: DemoActivity) -> ActivitySource {
        ActivitySource(
            isOwnProcessesOnly: activity.isOwnProcessesOnly,
            inputs: { activity.inputs(through: $0) },
            sessionStarts: { activity.sessionStarts(through: $0) },
            sensitiveReads: { activity.sensitiveReads(through: $0) }
        )
    }
}
