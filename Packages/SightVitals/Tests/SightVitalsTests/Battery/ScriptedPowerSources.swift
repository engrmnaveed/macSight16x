// SPDX-License-Identifier: Apache-2.0

@testable import SightVitals
import Synchronization

/// Power source snapshots handed out one per read in order, the last one for good, with no pause between attempts.
final class ScriptedPowerSources: Sendable {
    private let state: Mutex<(remaining: [PowerSourcesSnapshot?], reads: Int)>

    init(snapshots: [PowerSourcesSnapshot?]) {
        state = Mutex((snapshots, 0))
    }

    convenience init(_ snapshots: PowerSourcesSnapshot?...) {
        self.init(snapshots: snapshots)
    }

    /// How many reads have been made.
    var reads: Int {
        state.withLock { $0.reads }
    }

    /// Reads through this script, on a reader of its own.
    var read: PowerSourcesRead {
        read(pause: .zero)
    }

    /// Reads through this script, on a reader of its own, waiting `pause` between attempts.
    func read(pause: Duration) -> PowerSourcesRead {
        PowerSourcesRead(read: { self.next() }, pause: pause)
    }

    private func next() -> PowerSourcesSnapshot? {
        state.withLock { state in
            state.reads += 1
            return state.remaining.count > 1 ? state.remaining.removeFirst() : state.remaining.first.flatMap(\.self)
        }
    }
}

/// Runs `body` in a task of its own that is cancelled before `body` starts, and returns what it returned.
func inCancelledTask<Result: Sendable>(_ body: @escaping @Sendable () async -> Result) async -> Result {
    await Task {
        withUnsafeCurrentTask { $0?.cancel() }
        return await body()
    }.value
}
