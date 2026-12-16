// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightDemo
import SightExplain
import SightPresentation
import SightVitals

/// Makes demo mode's Activity feeds from the sample day (docs/engineering/views.md §13.5).
///
/// The sentence context (`ActivityContext`) and the sample day's activity are made the first time a window needs a
/// feed, not at launch, and kept for the rest of the run, so each later window reuses them. They are made on the main
/// actor as that first window is made (loading the bundled suffix list takes about 5 ms in a release build,
/// destinations.md §5), since a feed is made with its source and its context. The sample day is named with the registry
/// the sentences reserve names from, so an agent named by its registry entry is never read as a name that passes for
/// one.
@MainActor
final class DemoActivityFeeds {
    private let session: DemoSession
    private let connectivity: ActivityConnectivity
    private var made: (source: ActivitySource?, context: SentenceContext)?

    /// Makes the maker for a demo session, with the vitals provider whose network path says whether the Mac is
    /// offline. It reads nothing until the first feed.
    init(session: DemoSession, vitals: any VitalsProvider) {
        self.session = session
        connectivity = .vitals(vitals)
    }

    /// A feed for a window being made, on the demo clock.
    func makeFeed() -> ActivityFeed {
        let (source, context) = made ?? make()
        let clock = session.clock
        return ActivityFeed(source: source, context: context, connectivity: connectivity, now: { clock.now })
    }

    /// Reads the bundled files and makes the sample day's source, once.
    private func make() -> (source: ActivitySource?, context: SentenceContext) {
        let context = ActivityContext.bundled()
        let made = (source: Self.source(of: session, context: context), context: context.sentences)
        self.made = made
        return made
    }

    /// The sample day's activity as the timeline's source: its connections, the sessions that started in it, for the
    /// project a 4× row's detail strip names and for a row of their own, and the reads of a secret thing, each a row
    /// of the 4× table. A sample table that is refused, which the demo's tests hold to never happen, leaves Activity
    /// with no source, and one log line says so.
    private static func source(of session: DemoSession, context: ActivityContext) -> ActivitySource? {
        do {
            let activity = try DemoActivity(
                scenario: session.scenario,
                suffixes: context.sentences.suffixes,
                registry: context.registry
            )
            return ActivitySource(
                inputs: { activity.inputs(through: $0) },
                sessionStarts: { activity.sessionStarts(through: $0) },
                sensitiveReads: { activity.sensitiveReads(through: $0) }
            )
        } catch {
            SightLog(.app).error("The sample day's activity was refused: Activity has no source")
            return nil
        }
    }
}
