// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightDemo
import SightPresentation
import SightVitals

/// Makes demo mode's Agents feeds from the sample day (docs/engineering/views.md §14.6), over the same activity and the
/// same sentence context as Activity's (`DemoDay`), so the list and the timeline tell one day.
///
/// The day's agents are made with the first feed and kept for the rest of the run. The list itself is read by the feed,
/// off the main actor, and only while Agents can be seen.
@MainActor
final class DemoAgentsFeeds {
    private let day: DemoDay
    private let connectivity: ActivityConnectivity

    /// The sample day's agents as the list's source, made with the first feed, or `nil` when a sample table was
    /// refused.
    private lazy var source: AgentsSource? = Self.source(of: day)

    /// Makes the maker for a sample day, with the vitals provider whose network path says whether the Mac is offline.
    /// It reads nothing until the first feed.
    init(day: DemoDay, vitals: any VitalsProvider) {
        self.day = day
        connectivity = .vitals(vitals)
    }

    /// A feed for a window being made, on the demo clock.
    func makeFeed() -> AgentsFeed {
        let clock = day.session.clock
        return AgentsFeed(
            source: source,
            context: day.reading.sentences,
            connectivity: connectivity,
            now: { clock.now }
        )
    }

    /// A sample table that is refused, which the demo's tests hold to never happen, leaves Agents with no source, and
    /// one log line says so.
    private static func source(of day: DemoDay) -> AgentsSource? {
        guard let activity = day.reading.activity else { return nil }
        do {
            let agents = try DemoAgents(scenario: day.session.scenario, activity: activity)
            return AgentsSource { agents.reading(at: $0) }
        } catch {
            SightLog(.app).error("The sample day's agents were refused: Agents has no source")
            return nil
        }
    }
}
