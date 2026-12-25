// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore

/// Processes from the sample day, reported as a provider reports what it sees, on a clock the caller moves.
///
/// Each stream starts with an opening, every process running at the clock's time ended by the `resynchronized`
/// marker, and that the first pass over the signatures is over, since the sample day has none still to read. Then it
/// reports each later start and exit once the clock reaches it. It never reads the processes of the Mac it runs on.
public struct DemoProcessProvider: ProcessProvider {
    private let scenario: DemoScenario
    private let clock: DemoClock

    /// Makes a provider that plays `scenario` on `clock`.
    public init(scenario: DemoScenario, clock: DemoClock) {
        self.scenario = scenario
        self.clock = clock
    }

    /// The demo table: every fact exact, for every account's processes.
    public func capabilities() async -> ProcessCapabilities {
        .demo
    }

    /// A new stream of the sample day's processes from the clock's time on.
    public func events() -> AsyncStream<ProcessEvent> {
        let start = clock.now
        return DemoReplay.stream(
            opening: scenario.processesRunning(at: start) + [.resynchronized, .firstPassEnded(start)],
            changes: scenario.processChanges.filter { $0.time > start },
            clock: clock
        )
    }

    /// Ignored: the demo reports every process as it happens.
    public func setProcessAttention(_: Attention) async {}
}
