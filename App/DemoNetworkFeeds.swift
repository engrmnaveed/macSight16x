// SPDX-License-Identifier: Apache-2.0

import SightDemo
import SightPresentation
import SightVitals

/// Makes demo mode's Network feeds from the sample day (docs/engineering/views.md §15.6), over the same activity and
/// the same sentence context as Activity's and Agents' (`DemoDay`), so the destinations, the timeline and the list of
/// agents tell one day.
///
/// The day itself is read by the feed, off the main actor, and only while Network can be seen.
@MainActor
final class DemoNetworkFeeds {
    private let day: DemoDay
    private let connectivity: ActivityConnectivity

    /// Makes the maker for a sample day, with the vitals provider whose network path says whether the Mac is offline.
    /// It reads nothing until the first feed.
    init(day: DemoDay, vitals: any VitalsProvider) {
        self.day = day
        connectivity = .vitals(vitals)
    }

    /// A feed for a window being made, on the demo clock. With no activity (`DemoDay`), Network has no source.
    func makeFeed() -> NetworkFeed {
        let (clock, scenario) = (day.session.clock, day.session.scenario)
        return NetworkFeed(
            source: day.reading.activity.map { DemoDayTelling(scenario: scenario, activity: $0).source },
            // An agent runs in one app of the sample day, Cursor, which has the mark for its own agent.
            running: nil,
            context: day.reading.sentences,
            refresh: .everyMinute,
            connectivity: connectivity,
            now: { clock.now }
        )
    }
}
