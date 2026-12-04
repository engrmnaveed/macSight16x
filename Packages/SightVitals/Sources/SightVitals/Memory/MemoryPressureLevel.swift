// SPDX-License-Identifier: Apache-2.0

import Dispatch
import SightCore
import Synchronization

/// The latest memory-pressure level reported, kept where a dispatch handler can write it and a read can take it.
final class MemoryPressureLevel: Sendable {
    private let level = Mutex<Observed<MemoryPressure>>(.unknown(.notReported))

    /// The level the latest event reported, or unknown before the first event and after an event that named more
    /// than one level.
    var current: Observed<MemoryPressure> {
        level.withLock { $0 }
    }

    /// Takes the level from an event, replacing what came before.
    func record(_ event: DispatchSource.MemoryPressureEvent) {
        let reported = MemoryPressure.reported(by: event)
        level.withLock { $0 = reported }
    }
}
