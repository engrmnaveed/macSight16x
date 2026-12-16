// SPDX-License-Identifier: Apache-2.0

// The entry of a clean spike for Scripts/check-notify-only: the one kernel value it reads and its timer, each on its
// pinned line. This file is never built: no target or package includes Scripts/fixtures.

import Darwin
import Dispatch

enum SpikeEntry {
    static func start(queue: DispatchQueue) -> any DispatchSourceTimer {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: .seconds(30), leeway: .seconds(1))
        timer.activate()
        return timer
    }

    static func productVersion() -> [UInt8] {
        var buffer = [CChar](repeating: 0, count: 32)
        var size = buffer.count - 1
        guard sysctlbyname("kern.osproductversion", &buffer, &size, nil, 0) == 0 else {
            return []
        }
        return buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }
    }
}
