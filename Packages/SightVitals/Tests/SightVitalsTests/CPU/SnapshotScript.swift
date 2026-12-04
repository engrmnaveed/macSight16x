// SPDX-License-Identifier: Apache-2.0

@testable import SightVitals
import Synchronization

/// Hands out snapshots in order, as the CPU source's reader, then `nil` for every read after the last.
final class SnapshotScript: Sendable {
    private let remaining: Mutex<[CPUSnapshot?]>

    init(_ snapshots: [CPUSnapshot?]) {
        remaining = Mutex(snapshots)
    }

    func next() -> CPUSnapshot? {
        remaining.withLock { $0.isEmpty ? nil : $0.removeFirst() }
    }
}
