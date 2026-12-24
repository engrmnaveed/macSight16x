// SPDX-License-Identifier: Apache-2.0

import Testing

/// How demo mode's hold is joined to the feed of the window, and that no join is made over again somewhere else.
extension HoldWindowSourceTests {
    /// Without its feed the source refuses every answer, and with a clock that stands still no answer ever counts.
    static let demo = Wiring("the demo's hold has its feed, and a clock that goes", "DemoHoldFeed.swift", """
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
    private final class HoldClock {
        private lazy var start = ContinuousClock.now
        var passed: Duration {
            start.duration(to: .now)
        }
    }
    """)

    /// The app's sources that can reach the feed, the window or its turns.
    private static let files = [
        "HoldPromptWindow.swift", "HoldPromptController.swift", "HoldPromptTurns.swift", "DemoHoldFeed.swift",
        "AppDelegate.swift",
    ]

    /// Each has room for one closure, and the last one set is the one that is called. The blocks hold that the right
    /// one is set, and this that no other is.
    @Test(arguments: ["onChange", "onAnnounce", "pressAge", "onEnd", "onEvent", "onStanding"])
    func `whoever is told of something is set once`(_ closure: String) throws {
        let lines = try Self.files.flatMap(Self.code)
        let sets = lines.filter { $0.contains(".\(closure) = ") || $0.hasPrefix("\(closure) = ") }
        #expect(sets.count == 1, "\(sets)")
    }
}
