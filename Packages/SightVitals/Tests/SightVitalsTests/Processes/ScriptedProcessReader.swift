// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightVitals
import Synchronization

/// A reader that gives one scripted result per pass, the last one repeated, stamped with the time on the test's clock
/// when it is read, and counts the passes and the times it was told to forget.
final class ScriptedProcessReader: ProcessUsageReader {
    private struct State {
        var results: [Result<ProcessPass, SampleFailure>]
        var reads = 0
        var timesForgotten = 0
    }

    private let state: Mutex<State>
    private let clock: ManualClock

    init(_ results: [Result<ProcessPass, SampleFailure>], clock: ManualClock) {
        state = Mutex(State(results: results))
        self.clock = clock
    }

    /// A reader whose process 10 has used one more second of CPU at each pass than at the one before.
    static func steady(clock: ManualClock) -> ScriptedProcessReader {
        ScriptedProcessReader(
            (0 ..< 100).map { .success(ProcessFixtures.pass([ProcessFixtures.counters(10, cpuSeconds: Double($0))])) },
            clock: clock
        )
    }

    var reads: Int {
        state.withLock { $0.reads }
    }

    var timesForgotten: Int {
        state.withLock { $0.timesForgotten }
    }

    func forget() {
        state.withLock { $0.timesForgotten += 1 }
    }

    func read() async throws(SampleFailure) -> ProcessPass {
        let result = state.withLock { state in
            let index = min(state.reads, state.results.count - 1)
            state.reads += 1
            return state.results[index]
        }
        let seconds = clock.now.offset / .seconds(1)
        return try ProcessFixtures.stamped(result.get(), at: seconds)
    }
}
