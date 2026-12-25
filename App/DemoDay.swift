// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightDemo
import SightExplain

/// The one sample day every section of demo mode's main window reads (docs/engineering/views.md §13.5, §14.7, §15.6),
/// and the agents in Glance (§16.3) and the hold prompt (§12.14): its activity and what its sentences are made with,
/// so that two of them can never disagree about it.
///
/// Both are made the first time a window needs a feed or Glance opens, not at launch unless the hold prompt is asked
/// for, and kept for the rest of the run, so whatever comes later reuses them. Settings' Privacy and data tab needs the
/// second alone (§20.7) and makes no more. They are made on the main actor at that moment (loading the bundled suffix
/// list takes about 5 ms in a release build, destinations.md §5), since a feed is given its source and its context
/// together. The day is named with the registry the sentences reserve names from, so an agent named by its registry
/// entry is never read as a name that passes for one.
@MainActor
final class DemoDay {
    /// The day as it was read.
    struct Reading {
        /// The day's activity, or `nil` when a sample table was refused, which the demo's tests hold to never happen.
        let activity: DemoActivity?
        /// What the sentences about it are made with.
        let sentences: SentenceContext
        /// The registry its agents are named with, or `nil` when the bundled copy was missing or refused.
        let registry: AgentRegistry?
    }

    /// The demo session the day belongs to.
    let session: DemoSession

    /// What watched the day's connections, and so what the sections can say of them.
    let observer: DemoObserver

    /// Where the registry and the suffix list are read from.
    private let files: Bundle

    /// The registry and what sentences are made with, read from the bundled files the first time they are asked for.
    private(set) lazy var context = ActivityContext.bundled(in: files)

    /// The day, read from the bundled files and the sample tables the first time a section asks for it.
    private(set) lazy var reading = Self.read(session, seenBy: observer, with: context)

    /// Makes the day of a demo session, as one observer saw it. It reads nothing until a section asks for it.
    ///
    /// The registry and the suffix list are the app's own. The tests of the app have no app around them, and give the
    /// folder that both are kept in.
    init(session: DemoSession, observer: DemoObserver, files: Bundle = .main) {
        self.session = session
        self.observer = observer
        self.files = files
    }

    /// Reads the day. A sample table that is refused leaves every section that reads the day with no source, and one
    /// log line says so.
    private static func read(
        _ session: DemoSession, seenBy observer: DemoObserver, with context: ActivityContext
    ) -> Reading {
        do {
            let activity = try DemoActivity(
                scenario: session.scenario,
                suffixes: context.sentences.suffixes,
                registry: context.registry,
                observer: observer
            )
            return Reading(activity: activity, sentences: context.sentences, registry: context.registry)
        } catch {
            SightLog(.app).error(
                "The sample day's activity was refused: Now, Activity, Agents, Network and Glance have no source"
            )
            return Reading(activity: nil, sentences: context.sentences, registry: context.registry)
        }
    }
}
