// SPDX-License-Identifier: Apache-2.0

import SightNet

/// Connections from the sample day, reported as a provider reports what it sees, on a clock the caller moves.
///
/// Each stream starts with an opening, every connection open at the clock's time ended by the `resynchronized`
/// marker, then reports each later change once the clock reaches it. It never observes anything; what it holds or stops
/// is sample data.
public struct DemoConnectionProvider: ConnectionProvider {
    private let scenario: DemoScenario
    private let clock: DemoClock

    /// Makes a provider that plays `scenario` on `clock`.
    public init(scenario: DemoScenario, clock: DemoClock) {
        self.scenario = scenario
        self.clock = clock
    }

    /// The demo table: every fact exact, names from every source, and able to enforce on sample data.
    public func capabilities() async -> ProviderCapabilities {
        .demo
    }

    /// A new stream of the sample day's connections from the clock's time on.
    public func events() -> AsyncStream<ConnectionEvent> {
        let start = clock.now
        return DemoReplay.stream(
            opening: scenario.connectionsOpen(at: start) + [.resynchronized],
            changes: scenario.connectionChanges.filter { $0.time > start },
            clock: clock
        )
    }

    /// Ignored: the demo reports every connection as it happens.
    public func setConnectionAttention(_: Attention) async {}
}
