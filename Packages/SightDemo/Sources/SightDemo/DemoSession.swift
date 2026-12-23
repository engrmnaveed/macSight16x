// SPDX-License-Identifier: Apache-2.0

/// Everything demo mode serves: the sample day, the clock it plays on, and a provider for each area.
///
/// The clock waits at midnight of the sample day until `start()`. A consumer that subscribes before then
/// receives the whole day so far, as a store that had been running all day would hold it; one that subscribes
/// after receives what is open at 10:02 and nothing older.
public struct DemoSession: Sendable {
    /// The sample day.
    public let scenario: DemoScenario

    /// Demo time. Only `start()`, `startAtHold()` and tests move it.
    public let clock: DemoClock

    /// The sample day's connections.
    public let connections: DemoConnectionProvider

    /// The sample day's processes.
    public let processes: DemoProcessProvider

    /// The sample day's vitals: the hour that ends at its "now".
    public let vitals: DemoVitalsProvider

    /// The sample day's vitals history: thirty-one days that end at its "now", the last hour of them the hour `vitals`
    /// serves.
    public let history: DemoHistoryProvider

    /// The sample day's per-process figures at its "now": the apps that use the most, with their processes.
    public let processUsage: DemoProcessUsageProvider

    /// Makes a session that plays `scenario` on a sample Mac, the copy guide's laptop unless told otherwise, waiting at
    /// the start of its day. Only `vitals` and `history` are told which Mac it is.
    public init(scenario: DemoScenario, mac: DemoMac = .laptop) {
        let clock = DemoClock(start: scenario.dayStart)
        self.scenario = scenario
        self.clock = clock
        connections = DemoConnectionProvider(scenario: scenario, clock: clock)
        processes = DemoProcessProvider(scenario: scenario, clock: clock)
        // One table of sample vitals for both, so the history's last hour is the hour.
        let sampleVitals = DemoVitals(now: scenario.now, mac: mac)
        vitals = DemoVitalsProvider(vitals: sampleVitals, clock: clock)
        history = DemoHistoryProvider(vitals: sampleVitals, clock: clock)
        processUsage = DemoProcessUsageProvider(scenario: scenario, clock: clock)
    }

    /// Plays the sample day up to its "now". Call it once the consumers are listening.
    public func start() {
        clock.advance(to: scenario.now)
    }

    /// Plays the sample day up to the hold prompt's moment, 09:40:13, and no further (`DemoHold`), so that every screen
    /// shows the hold that the prompt is about, still waiting.
    public func startAtHold() {
        clock.advance(to: DemoHold.asked(in: scenario))
    }
}
