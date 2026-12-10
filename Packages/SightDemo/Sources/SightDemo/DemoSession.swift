// SPDX-License-Identifier: Apache-2.0

/// Everything demo mode serves: the sample day, the clock it plays on, and a provider for each area.
///
/// The clock waits at midnight of the sample day until `start()`. A consumer that subscribes before then
/// receives the whole day so far, as a store that had been running all day would hold it; one that subscribes
/// after receives what is open at 10:02 and nothing older.
public struct DemoSession: Sendable {
    /// The sample day.
    public let scenario: DemoScenario

    /// Demo time. Only `start()` and tests move it.
    public let clock: DemoClock

    /// The sample day's connections.
    public let connections: DemoConnectionProvider

    /// The sample day's processes.
    public let processes: DemoProcessProvider

    /// The sample day's vitals: the hour that ends at its "now".
    public let vitals: DemoVitalsProvider

    /// Makes a session that plays `scenario`, waiting at the start of its day.
    public init(scenario: DemoScenario) {
        let clock = DemoClock(start: scenario.dayStart)
        self.scenario = scenario
        self.clock = clock
        connections = DemoConnectionProvider(scenario: scenario, clock: clock)
        processes = DemoProcessProvider(scenario: scenario, clock: clock)
        vitals = DemoVitalsProvider(scenario: scenario, clock: clock)
    }

    /// Plays the sample day up to its "now". Call it once the consumers are listening.
    public func start() {
        clock.advance(to: scenario.now)
    }
}
