// SPDX-License-Identifier: Apache-2.0

import Synchronization

/// How many calls of `handleNewFlow` are running at once, from one atomic counter (ruling D8).
///
/// Whether the system ever calls `handleNewFlow` for two flows at the same time is not documented (**Verify**). If it
/// never does, a slow call holds up every new flow on the Mac; if it does, a lock in the call can be contended. Each
/// call adds one when it begins and takes one away when it ends, and `FilterState` keeps the most it ever saw. Neither
/// step waits or takes a lock.
final class NewFlowCalls: Sendable {
    private let running = Atomic<Int>(0)

    init() {}

    /// Notes that a call began, and gives how many are running now, this one counted.
    func begin() -> Int {
        running.wrappingAdd(1, ordering: .relaxed).newValue
    }

    /// Notes that a call ended.
    func end() {
        _ = running.wrappingSubtract(1, ordering: .relaxed)
    }
}
