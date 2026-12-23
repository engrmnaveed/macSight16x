// SPDX-License-Identifier: Apache-2.0

@testable import SightStore
import Synchronization

/// A disk that has as much room as the test says, and counts how often it is asked.
final class MadeRoom: Sendable {
    private let state: Mutex<(free: Int64?, asked: Int)>

    init(free: Int64?) {
        state = Mutex((free, 0))
    }

    var asked: Int {
        state.withLock(\.asked)
    }

    func free(_ bytes: Int64?) {
        state.withLock { $0.free = bytes }
    }

    var room: DiskRoom {
        DiskRoom {
            self.state.withLock { state in
                state.asked += 1
                return state.free
            }
        }
    }
}
