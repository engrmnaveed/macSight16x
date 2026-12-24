// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightDemo
import SightExplain
import SightPresentation

/// Makes the hold prompt's feed from the sample day's one hold (`--demo-hold`; docs/engineering/views.md §12.14), over
/// the same activity and the same sentence context as every section's (`DemoDay`). Nothing real is held, and nothing an
/// answer does leaves this feed.
@MainActor
enum DemoHoldFeed {
    /// The feed, or `nil` when the registry or a sample table was refused, which the demo's tests hold to never happen
    /// and one log line says.
    static func make(day: DemoDay) -> HoldPromptFeed? {
        let reading = day.reading
        guard let activity = reading.activity, let registry = reading.registry else {
            SightLog(.app).error("The sample day has no registry or no activity: there is no hold to show")
            return nil
        }
        do {
            let hold = try DemoHold(scenario: day.session.scenario, activity: activity, registry: registry)
            let clock = HoldClock()
            let source = DemoHoldSource(
                policy: hold.policy,
                compiler: hold.compiler,
                compile: { try hold.compile($0, generation: $1) },
                words: { hold.words(of: $0, context: reading.sentences) },
                clock: { hold.moment(after: clock.passed) }
            )
            let feed = HoldPromptFeed(queue: hold.queue, source: source, formatter: reading.sentences.formatter)
            source.feed = feed
            return feed
        } catch {
            SightLog(.app).error("The sample day's hold was refused: there is no hold to show")
            return nil
        }
    }

    /// How much time has passed since the prompt first asked, so that it comes with the copy guide's 24 seconds however
    /// long the app took to start. It goes on while the Mac sleeps, as a hold's deadline does.
    private final class HoldClock {
        private lazy var start = ContinuousClock.now

        var passed: Duration {
            start.duration(to: .now)
        }
    }
}
