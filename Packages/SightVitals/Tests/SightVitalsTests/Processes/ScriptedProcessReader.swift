// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightVitals
import Synchronization

/// A reader that gives one scripted result per pass, the last one repeated, and counts the passes.
final class ScriptedProcessReader: ProcessUsageReader {
    private struct State {
        var results: [Result<ProcessPass, SampleFailure>]
        var reads = 0
    }

    private let state: Mutex<State>

    init(_ results: [Result<ProcessPass, SampleFailure>]) {
        state = Mutex(State(results: results))
    }

    /// A reader whose process 10 has used one more second of CPU at each pass than at the one before.
    static func steady() -> ScriptedProcessReader {
        ScriptedProcessReader((0 ..< 100).map { .success(ProcessFixtures.pass([ProcessFixtures.counters(
            10,
            cpuSeconds: Double($0)
        )])) })
    }

    var reads: Int {
        state.withLock { $0.reads }
    }

    func read() async throws(SampleFailure) -> ProcessPass {
        let result = state.withLock { state in
            let index = min(state.reads, state.results.count - 1)
            state.reads += 1
            return state.results[index]
        }
        return try result.get()
    }
}
