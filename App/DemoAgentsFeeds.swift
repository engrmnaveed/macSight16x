// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightDemo
import SightExplain
import SightPresentation
import SightVitals

/// Makes demo mode's Agents feeds from the sample day (docs/engineering/views.md §14.7), the feed of the agents in
/// Glance (§16.3), and what the Now page reads of the day (§16.6), over the same activity and the same sentence context
/// as Activity's (`DemoDay`), so that the list, Glance, the Now page and the timeline tell one day.
///
/// The day's agents are made with the first feed, or as Glance or Now first shows, and kept for the rest of the run.
/// They are read by the feeds, off the main actor, and only while Agents, Glance or Now can be seen.
@MainActor
final class DemoAgentsFeeds {
    /// The sample day.
    let day: DemoDay
    private let connectivity: ActivityConnectivity

    /// The sample day's agents as the source of all three, made the first time one asks, or `nil` when a sample table
    /// was refused.
    private lazy var source: AgentsSource? = Self.source(of: day)

    /// Whether the sample day is told as one whose connections were only looked at now and then.
    var isOfLooks: Bool {
        !day.observer.countsData
    }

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
            // Nothing in demo mode says when there is new data, so the list has the view's own minute.
            refresh: .everyMinute,
            connectivity: connectivity,
            now: { clock.now }
        )
    }

    /// The feed of what stands under Glance's strip, on the demo clock. It asks for the day as Glance first opens, and
    /// reads it once at each opening and once more for a row that is opened.
    ///
    /// Nothing in demo mode says when there is new data, so the feed has a minute of its own. That minute goes by the
    /// demo clock, which stands still, so it never passes.
    func makeGlanceFeed() -> GlanceActorsFeed {
        let clock = day.session.clock
        return GlanceActorsFeed(
            isOfLooks: isOfLooks,
            refresh: .everyMinute,
            now: { clock.now },
            source: { [self] in
                source.map { GlanceActorsFeed.Source($0, context: day.reading.sentences) }
            }
        )
    }

    /// What the Now page of a window reads: the day's agents, the lines of that window's own Activity feed, and the
    /// sample day once more, for the lines since the person last looked.
    func nowSource(beside activity: ActivityFeed) -> NowFeed.Source? {
        guard let source, let sample = day.reading.activity else { return nil }
        return NowFeed.Source(
            source,
            activity: activity,
            sinceLook: DemoDayTelling(scenario: day.session.scenario, activity: sample).source,
            context: day.reading.sentences
        )
    }

    /// A sample table that is refused, which the demo's tests hold to never happen, leaves Agents, Glance and Now with
    /// no source, and one log line says so.
    private static func source(of day: DemoDay) -> AgentsSource? {
        guard let activity = day.reading.activity else { return nil }
        do {
            let agents = try DemoAgents(scenario: day.session.scenario, activity: activity)
            return AgentsSource(browsers: .sampleDay) { agents.reading(at: $0) }
        } catch {
            SightLog(.app).error("The sample day's agents were refused: Agents, Glance and Now have no source")
            return nil
        }
    }
}
