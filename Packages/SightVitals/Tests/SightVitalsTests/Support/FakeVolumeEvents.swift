// SPDX-License-Identifier: Apache-2.0

@testable import SightVitals
import Synchronization

/// DiskArbitration for tests: it counts the watches started and stopped, and calls their handlers when the test says.
final class FakeVolumeEvents: Sendable {
    private struct State {
        var nextID = 0
        var active: [Int: @Sendable () -> Void] = [:]
        var started = 0
    }

    private let state = Mutex(State())

    /// The seam the sources take.
    var events: VolumeEvents {
        VolumeEvents(watch: { handler in
            let id = self.state.withLock { state in
                state.nextID += 1
                state.active[state.nextID] = handler
                state.started += 1
                return state.nextID
            }
            return {
                _ = self.state.withLock { $0.active.removeValue(forKey: id) }
            }
        })
    }

    /// How many watches were ever started.
    var started: Int {
        state.withLock { $0.started }
    }

    /// How many watches were started and not stopped.
    var active: Int {
        state.withLock { $0.active.count }
    }

    /// Calls every active handler once, as DiskArbitration would on an event.
    func fire() {
        let handlers = state.withLock { Array($0.active.values) }
        for handler in handlers {
            handler()
        }
    }
}
